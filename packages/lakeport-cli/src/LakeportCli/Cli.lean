import LakeportCli.Init
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Doctor
import LakeportCli.Setup
import LakeportCli.SelfUpdate
import LakeportCli.LpCss
import LakeportCli.CssParser
import LakeportCli.ApiCheck
import LakeportCli.LpTsx
import LakeportCli.WasmNatLit
import LakeportCli.Build
import LakeportCli.Reachability
import LakeportCli.DevServer
import LakeportCli.Mcp
import LakeportCli.VerifyStage3b
import LakeportCli.SizeReport
import LakeportCli.TestCompiler

namespace LakeportCli.Cli

def usageText : String :=
  "Lakeport unified .lp/.css compiler, multi-target bundler, Stage 3b verifier, HMR & MCP server (Lean 4.35)\n\n" ++
  "Usage:\n" ++
  "  lakeport init <dir> [--template default|tailwind|mobile|blank] [--targets web,android,ios,desktop] [--tailwind|--no-tailwind] [--no-setup] [--yes]\n" ++
  "  lakeport setup [--web] [--android] [--ios] [--desktop] [--all] [--check] [--dry-run] [--offline] [--json]\n" ++
  "  lakeport upgrade [--version <v>] [--prefix <dir>] [--source <url-or-file>] [--dry-run]\n" ++
  "  lakeport rollback [--prefix <dir>] [--dry-run]\n" ++
  "  lakeport doctor [--target web|android|ios|desktop|all] [--fix] [--json] [--strict]\n" ++
  "  lakeport check <project-dir> [--target web|android|ios|macos|linux|windows] [--no-precheck] [--no-reachability]\n" ++
  "                 [--fail-on-unused] [--include-deps] [--exclude-symbol SYM] [--exclude-module MOD]\n" ++
  "                 [--diagnostics-json FILE] [--reachability-json FILE]\n" ++
  "  lakeport build <web|android|ios|macos|linux|windows> <project-dir> [--release] [--distribute] [--package deb|tarball|appdir|dmg|ipa|msix|aab]\n" ++
  "                 [--keystore FILE --key-alias ALIAS --keystore-password-env ENV --key-password-env ENV]\n" ++
  "                 [--signing-identity ID] [--provisioning-profile FILE] [--team-id TEAM]\n" ++
  "                 [--ssg|--spa] [--split|--no-split] [--install-udid UDID] [--diagnostics-json FILE]\n" ++
  "      --release       -Oz/LTO/gc-sections (+ wasm-opt -Oz for web); Android/iOS/macOS release require signing credentials\n" ++
  "      --distribute    verified production distribution (implies --release); fails closed unless real signing credentials/profiles are configured\n" ++
  "      --package FMT   emit OS package format (linux: deb|tarball|appdir; macos: dmg; ios: ipa; windows: msix; android: aab); fails closed on missing metadata/icon/tools/signing\n" ++
  "      --ssg/--spa     web only: override [lakeport.web].mode (ssg = build-time multi-entry pre-render, zero SSR)\n" ++
  "      --split/--no-split  web only: enable/disable Binaryen wasm-split multi-chunk code splitting\n" ++
  "  lakeport internal android-framework --abi <arm64-v8a|x86_64> --closure <dir> --out <file.a> [--android-runtime <dir>] [--ndk <dir>] [--min-sdk N] [--receipt FILE]\n" ++
  "  lakeport package <deb|tarball|appdir|dmg|ipa|msix|aab> [--binary FILE] [--lpcss FILE] [--icon FILE] [--name NAME] [--bundle-id ID] [--version VER] [--title TITLE] [--description DESC] [--maintainer MAINT] --out PATH [--distribute]\n" ++
  "  lakeport size <project-dir> [--target web|linux|android|macos|ios|all] [--json] [--top N] [--budget-kb N]\n" ++
  "  lakeport prepare-native <project-dir> --target <android|ios|macos|linux|windows> [--diagnostics-json FILE]\n" ++
  "  lakeport compile-lpcss <in.css> <out.lpcss> [--json <rules.json>]\n" ++
  "  lakeport inspect-lpcss <file.lpcss>\n" ++
  "  lakeport api-check <dex-or-apk> <api-versions.xml> <dexdump> <min-sdk> [activity.java]\n" ++
  "  lakeport dev <project-dir> [--platform web|linux|windows|android|macos|ios] [--port PORT] [--host HOST] [--no-mcp] [--ready-port-file FILE]\n" ++
  "  lakeport mcp [--project <dir>] [--url <http://.../_lakeport/mcp>]\n" ++
  "  lakeport serve <dir> [--port PORT] [--host HOST] [--ready-port-file FILE]\n" ++
  "  lakeport verify-stage3b [--no-node] [--no-stage3] [--strict]\n" ++
  "  lakeport test [<project-dir>] [--target web|android|ios|macos|linux|windows] [-k PATTERN]\n" ++
  "  lakeport test --framework [-k PATTERN]\n" ++
  "  lakeport --dump-tsx-schema\n"

private def emitDiags (diags : Array Diag) (jsonOutOpt : Option String) : IO Unit := do
  for d in diags do
    IO.eprintln d.format
  if let some p := jsonOutOpt then
    if !p.isEmpty then
      let arr := Lean.Json.arr (diags.map Diag.toJson)
      let rendered := arr.pretty 1 ++ "\n"
      if p == "-" then
        IO.print rendered
      else
        let fp := System.FilePath.mk p
        if let some par := fp.parent then
          IO.FS.createDirAll par
        IO.FS.writeFile fp rendered

private def emitJsonFileOrStdout (jsonVal : Lean.Json) (outOpt : Option String) : IO Unit := do
  if let some p := outOpt then
    if !p.isEmpty then
      let rendered := jsonVal.pretty 2 ++ "\n"
      if p == "-" then
        IO.print rendered
      else
        let fp := System.FilePath.mk p
        if let some par := fp.parent then
          IO.FS.createDirAll par
        IO.FS.writeFile fp rendered

private def fmtElapsed (t0 t1 : UInt64) : String :=
  let tenths := ((t1 - t0).toNat + 50) / 100
  s!"{tenths / 10}.{tenths % 10}s"

private def handleBuildResult (cmd : String) (diagJsonOpt : Option String)
    (res : Except CliError Build.BuildResult) (onSuccess : Build.BuildResult → IO Unit) : IO UInt32 := do
  match res with
  | .ok br =>
    emitDiags br.diags diagJsonOpt
    onSuccess br
    pure 0
  | .error (.buildFailed diags phase) =>
    emitDiags diags diagJsonOpt
    let errCount := (diags.filter (·.severity == "error")).size
    IO.eprintln s!"lakeport {cmd}: FAILED in {phase} ({errCount} error(s))"
    pure 1
  | .error e =>
    IO.eprintln s!"lakeport: error: {e}"
    pure 2

private def runCheckCmd (args : List String) : IO UInt32 := do
  let mut projectOpt : Option String := none
  let mut target := "web"
  let mut precheck := true
  let mut runReachability := true
  let mut failOnUnused := false
  let mut includeDeps := false
  let mut excludeSymbols : Array String := #[]
  let mut excludeModules : Array String := #[]
  let mut diagJson : Option String := none
  let mut reachJson : Option String := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      IO.println usageText
      return 0
    | "--no-precheck" :: tl =>
      precheck := false
      rest := tl
    | "--reachability" :: tl | "--unused" :: tl =>
      runReachability := true
      rest := tl
    | "--no-reachability" :: tl =>
      runReachability := false
      rest := tl
    | "--fail-on-unused" :: tl | "--deny-unused" :: tl =>
      failOnUnused := true
      runReachability := true
      rest := tl
    | "--include-deps" :: tl =>
      includeDeps := true
      rest := tl
    | "--exclude-symbol" :: v :: tl =>
      excludeSymbols := excludeSymbols.push v
      runReachability := true
      rest := tl
    | "--exclude-module" :: v :: tl =>
      excludeModules := excludeModules.push v
      runReachability := true
      rest := tl
    | "--target" :: v :: tl =>
      target := v
      rest := tl
    | ["--diagnostics-json"] =>
      diagJson := some "-"
      rest := []
    | "--diagnostics-json" :: v :: tl =>
      if v.startsWith "--" then
        diagJson := some "-"
        rest := v :: tl
      else
        diagJson := some v
        rest := tl
    | ["--reachability-json"] =>
      reachJson := some "-"
      runReachability := true
      rest := []
    | "--reachability-json" :: v :: tl =>
      runReachability := true
      if v.startsWith "--" then
        reachJson := some "-"
        rest := v :: tl
      else
        reachJson := some v
        rest := tl
    | hd :: tl =>
      if hd.startsWith "--target=" then
        target := strDrop hd 9
        rest := tl
      else if hd.startsWith "--diagnostics-json=" then
        diagJson := some (strDrop hd 19)
        rest := tl
      else if hd.startsWith "--reachability-json=" then
        reachJson := some (strDrop hd 20)
        runReachability := true
        rest := tl
      else if hd.startsWith "--exclude-symbol=" then
        excludeSymbols := excludeSymbols.push (strDrop hd 17)
        runReachability := true
        rest := tl
      else if hd.startsWith "--exclude-module=" then
        excludeModules := excludeModules.push (strDrop hd 17)
        runReachability := true
        rest := tl
      else if hd.startsWith "-" then
        IO.eprintln s!"lakeport check: unknown option '{hd}'"
        return 2
      else if projectOpt.isNone then
        projectOpt := some hd
        rest := tl
      else
        IO.eprintln s!"lakeport check: unexpected argument '{hd}'"
        return 2
    | [] => break

  if !Project.allBuildTargets.contains target then
    IO.eprintln s!"lakeport check: invalid --target '{target}' (expected web|android|ios|macos|linux|windows)"
    return 2
  let some proj := projectOpt | do
    IO.eprintln "lakeport check: missing <project-dir>"
    return 2
  let projFp := System.FilePath.mk proj
  let t0 ← Ffi.nowMs
  let quietCheck := reachJson == some "-" || diagJson == some "-"
  let res ← Build.checkProject projFp target precheck quietCheck
  match res with
  | .error (.buildFailed diags phase) =>
    emitDiags diags diagJson
    let errCount := (diags.filter (·.severity == "error")).size
    IO.eprintln s!"lakeport check: FAILED in {phase} ({errCount} error(s))"
    return 1
  | .error e =>
    IO.eprintln s!"lakeport: error: {e}"
    return 2
  | .ok br =>
    let mut allDiags := br.diags
    let mut reachNote := ""
    let mut unusedFound := false
    if runReachability then
      let rOpts : Reachability.ReachabilityOptions := {
        target
        ensureCompiled := false
        includeDeps
        excludeSymbols
        excludeModules
      }
      match ← Reachability.analyzeReachability projFp rOpts with
      | .ok (rJson, rDiags) =>
        allDiags := allDiags ++ rDiags
        unusedFound := !rDiags.isEmpty
        emitJsonFileOrStdout rJson reachJson
        if !rDiags.isEmpty then
          let unreachCnt := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "unreachableDeclarationCount").toOption).getD 0
          let anchoredCnt := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "proofAnchoredRuntimeDeclarationCount").toOption).getD 0
          let orphanCnt := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "orphanedTheoremCount").toOption).getD 0
          let remLines := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "totalRemovableLines").toOption).getD 0
          reachNote := s!", {unreachCnt} unused + {anchoredCnt} proof-anchored decl(s), {orphanCnt} orphaned theorem(s), {remLines} removable line(s)"
      | .error re =>
        IO.eprintln s!"lakeport check: reachability warning: {re}"
    emitDiags allDiags diagJson
    let t1 ← Ffi.nowMs
    if failOnUnused && unusedFound then
      IO.eprintln s!"lakeport check: FAILED (--fail-on-unused: {br.order.size} modules{reachNote}, {fmtElapsed t0 t1})"
      return 1
    if !quietCheck then
      IO.println s!"lakeport check: ok ({br.order.size} modules{reachNote}, {fmtElapsed t0 t1})"
    return 0

private def runBuildCmd (args : List String) : IO UInt32 := do
  let opts ← match Build.parseBuildCliArgs args with
    | .help =>
      IO.println usageText
      return 0
    | .err msg =>
      IO.eprintln msg
      return 2
    | .ok o => pure o

  let target := opts.target
  let projFp := System.FilePath.mk opts.projectDir
  let profile := if opts.distribute then "distribute" else if opts.release then "release" else "debug"
  let t0 ← Ffi.nowMs

  match target with
  | "web" =>
    let res ← Build.buildWeb projFp none false opts.release opts.modeOpt (splitOverride := opts.splitOpt)
    handleBuildResult "build" opts.diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let ssgNote := if br.ssgRoutes > 0 then s!", ssg {br.ssgRoutes} route(s)" else ""
      IO.println s!"lakeport build web ({profile}): ok -> {br.distDir} (wasm {br.wasmBytes} bytes, gzip {br.wasmGzipBytes} bytes, obj cache {br.objCacheHits} hit/{br.objCacheMisses} miss{ssgNote}, {fmtElapsed t0 t1})"
  | "android" =>
    let res ← Build.buildAndroid projFp false opts.release
      (distribute := opts.distribute) (packageFormat := opts.packageFormat)
      (keystoreOpt := opts.keystore) (keyAliasOpt := opts.keyAlias)
      (keystorePasswordEnvOpt := opts.keystorePasswordEnv) (keyPasswordEnvOpt := opts.keyPasswordEnv)
    handleBuildResult "build" opts.diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let apkP := br.apkPath.getD (br.distDir / s!"{br.app.name}.apk")
      IO.println s!"lakeport build android ({profile}): ok -> {apkP} ({br.apkBytes} bytes, signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
  | "ios" =>
    let res ← Build.buildIos projFp opts.installUdid false opts.release
      (distribute := opts.distribute) (packageFormat := opts.packageFormat)
      (signingIdentityOpt := opts.signingIdentity)
      (provisioningProfileOpt := opts.provisioningProfile)
      (teamIdOpt := opts.teamId)
    handleBuildResult "build" opts.diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let appP := br.appBundlePath.getD (br.distDir / s!"{br.app.name}.app")
      IO.println s!"lakeport build ios ({profile}): ok -> {appP} (signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
  | "macos" =>
    let res ← Build.buildMacos projFp false opts.release
      (distribute := opts.distribute) (packageFormat := opts.packageFormat)
      (signingIdentityOpt := opts.signingIdentity)
      (provisioningProfileOpt := opts.provisioningProfile)
      (teamIdOpt := opts.teamId)
    handleBuildResult "build" opts.diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let appP := br.appBundlePath.getD (br.distDir / s!"{br.app.name}.app")
      IO.println s!"lakeport build macos ({profile}): ok -> {appP} (signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
  | "linux" =>
    let res ← Build.buildLinux projFp false opts.release (distribute := opts.distribute) (packageFormat := opts.packageFormat)
    handleBuildResult "build" opts.diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let binP := br.linuxBinPath.getD (br.distDir / br.app.name)
      let pkgSuffix := match br.packageArtifactPath with
        | some p => s!", package={p} ({br.packageArtifactBytes} bytes)"
        | none => ""
      IO.println s!"lakeport build linux ({profile}): ok -> {binP} (signing={br.signingStatus}, distributionVerified={br.distributionVerified}{pkgSuffix}, {fmtElapsed t0 t1})"
  | "windows" =>
    let res ← Build.buildWindows projFp false opts.release (distribute := opts.distribute)
      (packageFormat := opts.packageFormat)
      (certOpt := opts.cert) (certPasswordEnvOpt := opts.certPasswordEnv)
    handleBuildResult "build" opts.diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let exeP := br.windowsExePath.getD (br.distDir / s!"{br.app.name}.exe")
      IO.println s!"lakeport build windows ({profile}): ok -> {exeP} ({br.windowsExeBytes} bytes, signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
  | _ =>
    IO.eprintln s!"lakeport build: invalid target '{target}' (expected web|android|ios|macos|linux|windows)"
    pure 2

private def runPrepareNativeCmd (args : List String) : IO UInt32 := do
  let mut projectOpt : Option String := none
  let mut targetOpt : Option String := none
  let mut diagJson : Option String := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      IO.println usageText
      return 0
    | "--target" :: v :: tl =>
      targetOpt := some v
      rest := tl
    | "--diagnostics-json" :: v :: tl =>
      diagJson := some v
      rest := tl
    | hd :: tl =>
      if hd.startsWith "--target=" then
        targetOpt := some (strDrop hd 9)
        rest := tl
      else if hd.startsWith "--diagnostics-json=" then
        diagJson := some (strDrop hd 19)
        rest := tl
      else if hd.startsWith "-" then
        IO.eprintln s!"lakeport prepare-native: unknown option '{hd}'"
        return 2
      else if projectOpt.isNone then
        projectOpt := some hd
        rest := tl
      else
        IO.eprintln s!"lakeport prepare-native: unexpected argument '{hd}'"
        return 2
    | [] => break

  let some proj := projectOpt | do
    IO.eprintln "lakeport prepare-native: missing <project-dir>"
    return 2
  let some target := targetOpt | do
    IO.eprintln "lakeport prepare-native: --target <android|ios|macos|linux|windows> is required"
    return 2
  let t0 ← Ffi.nowMs
  let res ← Build.prepareNative (System.FilePath.mk proj) target
  handleBuildResult "prepare-native" diagJson res fun br => do
    let t1 ← Ffi.nowMs
    let natDir := br.nativeDir.getD (br.app.root / ".lakeport/native" / target)
    IO.println s!"lakeport prepare-native {target}: ok -> {natDir} ({br.nativeSourcesCount} C sources), {br.distDir}/bundle.lpcss ({fmtElapsed t0 t1})"

private def fixtureSidecarRuleJson (r : NativeRule) : Lean.Json :=
  let mf := LpCss.mediaFlags r.media
  let mn := r.media.min.map Ffi.f32Round |>.getD 0.0
  let mx := r.media.max.map Ffi.f32Round |>.getD 0.0
  let chainJson := r.chain.map LpCss.selectorCompoundToJson
  let declsJson := r.decls.map fun d =>
    .arr #[.str d.prop, .str d.value, .num (if d.important then 1 else 0)]
  Lean.Json.mkObj ([
    ("layerOrder", .num r.layerOrder.toNat),
    ("sourceOrder", .num r.sourceOrder.toNat),
    ("specificity", .num r.specificity.toNat),
    ("mediaFlags", .num mf.toNat),
    ("mediaRequirements", .num r.media.requirements.toNat),
    ("supports", .arr (r.supports.map LpCss.supportsOpToJson)),
    ("origin", .str r.origin),
    ("minWidth", Lean.toJson mn),
    ("maxWidth", Lean.toJson mx),
    ("chain", .arr chainJson),
    ("decls", .arr declsJson)
  ] ++ LpCss.extendedMediaJsonFields r.media ++ LpCss.containersJsonFields r)

private def runCompileLpcssCmd (args : List String) : IO UInt32 := do
  let (inPath, outPath, jsonOpt) ← match args with
    | ["--help"] | ["-h"] => IO.println usageText; return 0
    | [inp, outp] => pure (inp, outp, none)
    | [inp, outp, "--json", jp] => pure (inp, outp, some jp)
    | _ =>
      IO.eprintln "Usage: lakeport compile-lpcss <in.css> <out.lpcss> [--json <rules.json>]"
      return 2
  try
    let cssText ← IO.FS.readFile (System.FilePath.mk inPath)
    match CssParser.parseCss cssText inPath with
    | .error e =>
      IO.eprintln s!"lakeport compile-lpcss: {e}"
      return 1
    | .ok nodes =>
      let sh : Sheet := { path := inPath, kind := "global", nodes := nodes, canonical := inPath }
      let flat := CssParser.flattenAll #[sh]
      for sk in flat.skipped do
        IO.eprintln s!"lpcss-compile: warning: {sk.atPos}: skipped {sk.what} ({sk.reason})"
      match LpCss.encode flat.rules flat.keyframes flat.registrations flat.fontFaces flat.counterStyles flat.positionTries flat.fontFeatureValues flat.fontPaletteValues flat.viewTransitionRules with
      | .error e =>
        IO.eprintln s!"lakeport compile-lpcss: {e}"
        return 1
      | .ok bytes =>
        let outFp := System.FilePath.mk outPath
        if let some par := outFp.parent then
          IO.FS.createDirAll par
        IO.FS.writeBinFile outFp bytes
        if let some jp := jsonOpt then
          let decoded ← match LpCss.decode bytes with
            | .ok d => pure d
            | .error e => throw <| IO.userError s!"decode check failed: {e}"
          let side := Lean.Json.mkObj [
            ("schema", .str "lakeport.lpcss-fixture/1"),
            ("layers", .arr (flat.layers.map .str)),
            ("strings", .num decoded.strings.size),
            ("bytes", .num bytes.size),
            ("keyframes", .num decoded.keyframes.size),
            ("fontFaces", .num decoded.fontFaces.size),
            ("counterStyles", .num decoded.counterStyles.size),
            ("positionTries", .num decoded.positionTries.size),
            ("fontFeatureValues", .num decoded.fontFeatureValues.size),
            ("fontPaletteValues", .num decoded.fontPaletteValues.size),
            ("viewTransitionRules", .num decoded.viewTransitionRules.size),
            ("warnings", .arr (flat.skipped.map (fun s => .str s!"{s.atPos}: {s.what} ({s.reason})"))),
            ("rules", .arr (decoded.rules.mapIdx fun i r => fixtureSidecarRuleJson { r with origin := flat.rules[i]!.origin }))
          ]
          let jFp := System.FilePath.mk jp
          if let some par := jFp.parent then
            IO.FS.createDirAll par
          IO.FS.writeFile jFp (side.pretty 1 ++ "\n")
        IO.println s!"lpcss-compile: {inPath} -> {outPath} ({flat.rules.size} rules, {flat.keyframes.size} keyframes, {flat.fontFaces.size} font-faces, {bytes.size} bytes)"
        return 0
  catch e =>
    IO.eprintln s!"lakeport compile-lpcss: error: {e}"
    return 1

private def runApiCheckCmd (args : List String) : IO UInt32 := do
  let (dexPath, xmlPath, dexdumpPath, minSdkStr, actOpt) ← match args with
    | ["--help"] | ["-h"] => IO.println usageText; return 0
    | [d, x, dd, ms] => pure (d, x, dd, ms, none)
    | [d, x, dd, ms, act] => pure (d, x, dd, ms, some (System.FilePath.mk act))
    | _ =>
      IO.eprintln "Usage: lakeport api-check <dex-or-apk> <api-versions.xml> <dexdump> <min-sdk> [activity.java]"
      return 2
  let some minSdk := minSdkStr.toNat? | do
    IO.eprintln s!"lakeport api-check: invalid min-sdk '{minSdkStr}'"
    return 2
  try
    let rep ← ApiCheck.checkApkDexApi
      (System.FilePath.mk dexdumpPath)
      (System.FilePath.mk xmlPath)
      (System.FilePath.mk dexPath)
      minSdk
      actOpt
    IO.println (rep.pretty 1)
    return 0
  catch e =>
    IO.eprintln s!"lakeport api-check: {e}"
    return 1

private def runInspectLpcssCmd (args : List String) : IO UInt32 := do
  match args with
  | ["--help"] | ["-h"] =>
    IO.println usageText
    pure 0
  | [file] =>
    match ← LpCss.inspect (System.FilePath.mk file) with
    | .ok j =>
      IO.println (j.pretty 2)
      pure 0
    | .error e =>
      IO.eprintln s!"lakeport: error: {e}"
      pure 2
  | _ =>
    IO.eprintln "Usage: lakeport inspect-lpcss <file.lpcss>"
    pure 2

private def parseServerArgs (cmdName : String) (isDev : Bool) (args : List String) :
    IO (Option (String × String × UInt32 × String × Option System.FilePath × Bool × String)) := do
  let mut pathOpt : Option String := none
  let mut host := "0.0.0.0"
  let mut port : UInt32 := 8787
  let mut readyFile := ""
  let mut stopFlag : Option System.FilePath := none
  let mut platform := "web"
  let mut enableMcp := true
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--port" :: v :: tl | "-p" :: v :: tl =>
      match v.toNat? with
      | some n =>
        if n > 65535 then
          IO.eprintln s!"lakeport {cmdName}: port must be in 0..65535"
          return none
        port := UInt32.ofNat n; rest := tl
      | none => IO.eprintln s!"lakeport {cmdName}: invalid --port '{v}'"; return none
    | "--host" :: v :: tl =>
      host := v; rest := tl
    | "--ready-port-file" :: v :: tl =>
      readyFile := v; rest := tl
    | "--stop-flag-file" :: v :: tl =>
      stopFlag := some (System.FilePath.mk v); rest := tl
    | "--platform" :: v :: tl =>
      if !isDev || !Project.allBuildTargets.contains v then
        IO.eprintln "lakeport dev: --platform requires web|linux|windows|android|macos|ios"
        return none
      platform := v; rest := tl
    | "--no-mcp" :: tl =>
      if !isDev then
        IO.eprintln s!"lakeport {cmdName}: unknown option '--no-mcp'"
        return none
      enableMcp := false; rest := tl
    | hd :: tl =>
      if hd.startsWith "--platform=" && isDev then
        let v := strDrop hd 11
        if !Project.allBuildTargets.contains v then
          IO.eprintln s!"lakeport dev: invalid --platform '{v}'"
          return none
        platform := v; rest := tl
      else if hd.startsWith "--port=" then
        match (strDrop hd 7).toNat? with
        | some n =>
          if n > 65535 then
            IO.eprintln s!"lakeport {cmdName}: port must be in 0..65535"
            return none
          port := UInt32.ofNat n; rest := tl
        | none => IO.eprintln s!"lakeport {cmdName}: invalid {hd}"; return none
      else if hd.startsWith "--host=" then
        host := strDrop hd 7; rest := tl
      else if hd.startsWith "--ready-port-file=" then
        readyFile := strDrop hd 18; rest := tl
      else if hd.startsWith "--stop-flag-file=" then
        stopFlag := some (System.FilePath.mk (strDrop hd 17)); rest := tl
      else if hd.startsWith "-" then
        IO.eprintln s!"lakeport {cmdName}: unknown option '{hd}'"
        return none
      else if pathOpt.isNone then
        pathOpt := some hd; rest := tl
      else
        IO.eprintln s!"lakeport {cmdName}: unexpected argument '{hd}'"
        return none
    | [] => break
  match pathOpt with
  | some p => pure (some (p, host, port, readyFile, stopFlag, enableMcp, platform))
  | none =>
    IO.eprintln s!"lakeport {cmdName}: missing target path"
    pure none

private def runDevOrServeCmd (isDev : Bool) (args : List String) : IO UInt32 := do
  if args.contains "--help" || args.contains "-h" then
    IO.println usageText
    return 0
  let cmdName := if isDev then "dev" else "serve"
  let some (targetPath, host, port, readyFile, stopFlag, enableMcp, platform) ← parseServerArgs cmdName isDev args
    | return 2
  try
    if isDev then
      DevServer.runDevServer (System.FilePath.mk targetPath) host port readyFile stopFlag enableMcp platform
    else
      DevServer.serveStatic (System.FilePath.mk targetPath) host port readyFile
    pure 0
  catch e =>
    IO.eprintln s!"lakeport {cmdName}: error: {e}"
    pure 2

private def runMcpCmd (args : List String) : IO UInt32 := do
  let mut projectOpt : Option System.FilePath := none
  let mut urlOpt : Option String := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      -- Note: `--help` is human-invoked on CLI; normal MCP stdio invocations pass no `--help`.
      IO.println usageText
      return 0
    | "--project" :: v :: tl | "-C" :: v :: tl =>
      projectOpt := some (System.FilePath.mk v)
      rest := tl
    | "--url" :: v :: tl =>
      urlOpt := some v
      rest := tl
    | hd :: tl =>
      if hd.startsWith "--project=" then
        projectOpt := some (System.FilePath.mk (strDrop hd 10))
        rest := tl
      else if hd.startsWith "--url=" then
        urlOpt := some (strDrop hd 6)
        rest := tl
      else
        IO.eprintln s!"lakeport mcp: unknown argument '{hd}'"
        return 2
    | [] => break
  try
    Mcp.runStdioGateway { defaultProjectDir := projectOpt, defaultMcpUrl := urlOpt }
  catch e =>
    IO.eprintln s!"lakeport mcp: error: {e}"
    pure 1

private def runVerifyStage3bCmd (args : List String) : IO UInt32 := do
  let mut runNode := true
  let mut runStage3 := true
  let mut strict := false
  for a in args do
    match a with
    | "--help" | "-h" => IO.println usageText; return 0
    | "--no-node" => runNode := false
    | "--no-stage3" => runStage3 := false
    | "--strict" => strict := true
    | other =>
      IO.eprintln s!"lakeport verify-stage3b: unknown option '{other}'"
      return 2
  try
    VerifyStage3b.verifyStage3b runNode runStage3 strict (fun p => WasmNatLit.checkStage3bManifest p)
  catch e =>
    IO.eprintln s!"lakeport verify-stage3b: error: {e}"
    pure 1

private def isLakeportMonorepoDir (dir : System.FilePath) : IO Bool := do
  let hasCli ← (dir / "packages/lakeport-cli/src/LakeportCli/Cli.lean").pathExists
  let isCliDir ← (dir / "src/LakeportCli/Cli.lean").pathExists
  return hasCli || isCliDir

private def hasUserProjectManifest (dir : System.FilePath) : IO Bool := do
  let hasLake ← (dir / "lakefile.toml").pathExists
  let hasLp ← (dir / "lakeport.toml").pathExists
  return hasLake || hasLp

private def collectLeanTestFiles (projDir : System.FilePath) (patOpt : Option String) : IO (Array System.FilePath) := do
  let mut out : Array System.FilePath := #[]
  for sub in #["tests", "Tests", "test"] do
    let d := projDir / sub
    if ← d.pathExists then
      let rels ← Build.listFilesRelSorted d
      for rel in rels do
        if rel.endsWith ".lean" then
          let okPat := match patOpt with
            | none => true
            | some p => p.isEmpty || ((sub ++ "/" ++ rel).splitOn p).length > 1
          if okPat then
            out := out.push (d / rel)
  return out

private def runUserProjectTests (projFp : System.FilePath) (target : String) (patOpt : Option String) : IO UInt32 := do
  let t0 ← Ffi.nowMs
  let res ← Build.checkProject projFp target true false
  match res with
  | .error (.buildFailed diags phase) =>
    emitDiags diags none
    let errCount := (diags.filter (·.severity == "error")).size
    IO.eprintln s!"lakeport test: FAILED type-checking project in {phase} ({errCount} error(s))"
    return 1
  | .error e =>
    IO.eprintln s!"lakeport test: error: {e}"
    return 2
  | .ok br =>
    emitDiags br.diags none
    let testFiles ← collectLeanTestFiles br.app.root patOpt
    let mut passed : Nat := 0
    let mut failed : Nat := 0
    if !testFiles.isEmpty then
      let oleanDir := br.app.root / ".lakeport/build/olean"
      let mut leanPaths : Array String := #[oleanDir.toString]
      if ← Toolchain.oleanBaseSource.pathExists then
        leanPaths := leanPaths.push Toolchain.oleanBaseSource.toString
      let existingLp := (← IO.getEnv "LEAN_PATH").getD ""
      if !existingLp.isEmpty then
        leanPaths := leanPaths.push existingLp
      let sep := if System.Platform.isWindows then ";" else ":"
      let lpEnv := sep.intercalate leanPaths.toList
      for tf in testFiles do
        let disp ← Build.relDisplay tf
        let r ← IO.Process.output {
          cmd := Toolchain.leanBin.toString
          args := #["--run", tf.toString]
          cwd := some br.app.root
          env := #[("LEAN_PATH", some lpEnv)]
        }
        if r.exitCode == 0 then
          passed := passed + 1
          IO.println s!"  PASS  {disp}"
        else
          failed := failed + 1
          IO.eprintln s!"  FAIL  {disp} (exit {r.exitCode})"
          if !r.stdout.isEmpty then IO.eprintln r.stdout
          if !r.stderr.isEmpty then IO.eprintln r.stderr
    let t1 ← Ffi.nowMs
    if failed > 0 then
      IO.eprintln s!"lakeport test: FAILED ({passed} passed, {failed} failed, {br.order.size} module(s) checked, {fmtElapsed t0 t1})"
      return 1
    IO.println s!"lakeport test: ok ({br.order.size} module(s) verified, {passed} test file(s) passed, {fmtElapsed t0 t1})"
    return 0

private def runTestCmd (args : List String) : IO UInt32 := do
  let mut patOpt : Option String := none
  let mut frameworkMode := false
  let mut projectOpt : Option String := none
  let mut target := "web"
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ => IO.println usageText; return 0
    | "--framework" :: tl | "--compiler" :: tl => frameworkMode := true; rest := tl
    | "-k" :: p :: tl => patOpt := some p; rest := tl
    | "--target" :: v :: tl => target := v; rest := tl
    | hd :: tl =>
      if hd.startsWith "--target=" then
        target := strDrop hd 9
        rest := tl
      else if hd.startsWith "-" then
        IO.eprintln s!"lakeport test: unknown argument '{hd}'"
        return 2
      else if projectOpt.isNone then
        projectOpt := some hd
        rest := tl
      else
        IO.eprintln s!"lakeport test: unexpected argument '{hd}'"
        return 2
    | [] => break
  if frameworkMode then
    return ← TestCompiler.runAllTests patOpt
  match projectOpt with
  | some p =>
    return ← runUserProjectTests (System.FilePath.mk p) target patOpt
  | none =>
    let cwd ← IO.currentDir
    let isMono ← isLakeportMonorepoDir cwd
    let hasManifest ← hasUserProjectManifest cwd
    if hasManifest && !isMono then
      return ← runUserProjectTests cwd target patOpt
    else if isMono then
      return ← TestCompiler.runAllTests patOpt
    else
      IO.eprintln "lakeport test: no lakefile.toml or lakeport.toml in current directory (pass <project-dir> for a user app or --framework for Lakeport compiler self-tests)"
      return 2

private def runDoctorCmd (args : List String) : IO UInt32 := do
  let mut jsonOut := false
  let mut fix := false
  let mut strict := false
  let mut explicitTarget : Option String := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      IO.println Doctor.doctorUsageText
      return 0
    | "--json" :: tl => jsonOut := true; rest := tl
    | "--fix" :: tl => fix := true; rest := tl
    | "--strict" :: tl => strict := true; rest := tl
    | "--target" :: v :: tl => explicitTarget := some v.toLower; rest := tl
    | hd :: tl =>
      if hd.startsWith "--target=" then
        explicitTarget := some (strDrop hd 9).toLower
        rest := tl
      else
        IO.eprintln s!"lakeport doctor: unknown option '{hd}'"
        IO.eprintln Doctor.doctorUsageText
        return 2
    | [] => break

  let selectedTargets : Array String ← match explicitTarget with
    | none | some "all" => pure #["web", "android", "ios", "desktop"]
    | some "web" => pure #["web"]
    | some "android" => pure #["android"]
    | some "ios" => pure #["ios"]
    | some "desktop" | some "linux" | some "macos" | some "windows" => pure #["desktop"]
    | some other =>
      IO.eprintln s!"lakeport doctor: invalid --target '{other}' (expected web|android|ios|desktop|all)"
      return 2

  if fix then
    let _ ← Setup.runSetup { targets := selectedTargets, jsonOut := false }
    if !jsonOut then
      IO.println ""

  let report ← Doctor.runChecks selectedTargets
  if jsonOut then
    IO.println ((Doctor.reportToJson report).pretty 2)
  else
    Doctor.printHumanReport report

  let anyFail := report.checks.any (·.status == .fail)
  if anyFail then
    return 1
  if strict then
    let anyNotOk := report.checks.any (fun c => c.status != .ok)
    return if anyNotOk then 1 else 0
  match explicitTarget with
  | some t =>
    if t == "all" then
      let coreReady := (report.targets.find? (·.target == "core")).map (·.ready) |>.getD false
      return if coreReady then 0 else 1
    else
      let norm := if t == "linux" || t == "macos" || t == "windows" then "desktop" else t
      let coreReady := (report.targets.find? (·.target == "core")).map (·.ready) |>.getD false
      let tgtReady := (report.targets.find? (·.target == norm)).map (·.ready) |>.getD false
      return if coreReady && tgtReady then 0 else 1
  | none =>
    let coreReady := (report.targets.find? (·.target == "core")).map (·.ready) |>.getD false
    return if coreReady then 0 else 1

private def runPackageCmd (args : List String) : IO UInt32 := do
  match args with
  | [] | ["--help"] | ["-h"] =>
    IO.println usageText
    return 0
  | fmtRaw :: tail =>
    let fmt := fmtRaw.toLower
    if !Build.supportedPackageFormats.contains fmt then
      IO.eprintln s!"lakeport package: unsupported format '{fmtRaw}' (expected deb|tarball|appdir|dmg|ipa|msix|aab)"
      return 2
    let mut binaryOpt : Option String := none
    let mut lpcssOpt : Option String := none
    let mut iconOpt : Option String := none
    let mut appJsonOpt : Option String := none
    let mut fontsDirOpt : Option String := none
    let mut assetsDirOpt : Option String := none
    let mut nameOpt : Option String := none
    let mut bundleIdOpt : Option String := none
    let mut verOpt : Option String := none
    let mut titleOpt : Option String := none
    let mut descOpt : Option String := none
    let mut maintOpt : Option String := none
    let mut catsOpt : Option String := none
    let mut outOpt : Option String := none
    let mut distribute := false
    let mut signIdentityOpt : Option String := none
    let mut provProfileOpt : Option String := none
    let mut keystoreOpt : Option String := none
    let mut keyAliasOpt : Option String := none
    let mut keystorePassEnvOpt : Option String := none
    let mut keyPassEnvOpt : Option String := none
    let mut winCertOpt : Option String := none
    let mut linuxSignerOpt : Option String := none
    let mut jsonOut := false
    let mut rest := tail
    while !rest.isEmpty do
      match rest with
      | "--help" :: _ | "-h" :: _ => IO.println usageText; return 0
      | "--distribute" :: tl => distribute := true; rest := tl
      | "--json" :: tl => jsonOut := true; rest := tl
      | "--binary" :: v :: tl | "--exe" :: v :: tl => binaryOpt := some v; rest := tl
      | "--lpcss" :: v :: tl => lpcssOpt := some v; rest := tl
      | "--icon" :: v :: tl => iconOpt := some v; rest := tl
      | "--app-json" :: v :: tl => appJsonOpt := some v; rest := tl
      | "--fonts-dir" :: v :: tl => fontsDirOpt := some v; rest := tl
      | "--assets-dir" :: v :: tl => assetsDirOpt := some v; rest := tl
      | "--name" :: v :: tl => nameOpt := some v; rest := tl
      | "--bundle-id" :: v :: tl => bundleIdOpt := some v; rest := tl
      | "--version" :: v :: tl => verOpt := some v; rest := tl
      | "--title" :: v :: tl => titleOpt := some v; rest := tl
      | "--description" :: v :: tl => descOpt := some v; rest := tl
      | "--maintainer" :: v :: tl => maintOpt := some v; rest := tl
      | "--categories" :: v :: tl => catsOpt := some v; rest := tl
      | "--out" :: v :: tl => outOpt := some v; rest := tl
      | "--signing-identity" :: v :: tl => signIdentityOpt := some v; rest := tl
      | "--provisioning-profile" :: v :: tl => provProfileOpt := some v; rest := tl
      | "--keystore" :: v :: tl => keystoreOpt := some v; rest := tl
      | "--key-alias" :: v :: tl => keyAliasOpt := some v; rest := tl
      | "--keystore-password-env" :: v :: tl => keystorePassEnvOpt := some v; rest := tl
      | "--key-password-env" :: v :: tl => keyPassEnvOpt := some v; rest := tl
      | "--windows-cert" :: v :: tl => winCertOpt := some v; rest := tl
      | "--linux-signer" :: v :: tl => linuxSignerOpt := some v; rest := tl
      | hd :: tl =>
        if hd.startsWith "--out=" then outOpt := some (strDrop hd 6); rest := tl
        else if hd.startsWith "--binary=" then binaryOpt := some (strDrop hd 9); rest := tl
        else if hd.startsWith "--lpcss=" then lpcssOpt := some (strDrop hd 8); rest := tl
        else if hd.startsWith "--icon=" then iconOpt := some (strDrop hd 7); rest := tl
        else if hd.startsWith "--name=" then nameOpt := some (strDrop hd 7); rest := tl
        else if hd.startsWith "--bundle-id=" then bundleIdOpt := some (strDrop hd 12); rest := tl
        else if hd.startsWith "--version=" then verOpt := some (strDrop hd 10); rest := tl
        else if hd.startsWith "--title=" then titleOpt := some (strDrop hd 8); rest := tl
        else if hd.startsWith "--description=" then descOpt := some (strDrop hd 14); rest := tl
        else if hd.startsWith "--maintainer=" then maintOpt := some (strDrop hd 13); rest := tl
        else
          IO.eprintln s!"lakeport package: unknown or incomplete option '{hd}'"
          return 2
      | [] => break

    try
      match fmt with
      | "dmg" =>
        let envSig ← IO.getEnv "LAKEPORT_MACOS_SIGNING_IDENTITY"
        DesktopPackager.validateMacosPackageFormat {
          appName := nameOpt.getD "app", bundleId := bundleIdOpt.getD "dev.lakeport.app",
          title := titleOpt.getD "App", lpcss := "", generatedCDir := "", rootSymbol := "",
          outPath := System.FilePath.mk (outOpt.getD "out.dmg"),
          release := true, distribute := distribute,
          signingIdentity := signIdentityOpt.orElse (fun _ => envSig),
          packageFormat := some "dmg"
        }
        return 1
      | "msix" =>
        let envCert ← IO.getEnv "LAKEPORT_WINDOWS_CERT"
        DesktopPackager.validateWindowsPackageFormat {
          appName := nameOpt.getD "app", bundleId := bundleIdOpt.getD "dev.lakeport.app",
          title := titleOpt.getD "App", lpcss := "", generatedCDir := "", rootSymbol := "",
          outPath := System.FilePath.mk (outOpt.getD "out.msix"),
          release := true, distribute := distribute,
          windowsCertificate := winCertOpt.orElse (fun _ => envCert),
          packageFormat := some "msix"
        }
        return 1
      | "ipa" =>
        let envSig ← IO.getEnv "LAKEPORT_IOS_SIGNING_IDENTITY"
        let envProf ← IO.getEnv "LAKEPORT_IOS_PROVISIONING_PROFILE"
        IosPackager.validateIosPackageFormat {
          appName := nameOpt.getD "app", bundleId := bundleIdOpt.getD "dev.lakeport.app",
          title := titleOpt.getD "App", lpcss := "",
          outApp := System.FilePath.mk (outOpt.getD "out.ipa"),
          release := true, distribute := distribute,
          signingIdentity := signIdentityOpt.orElse (fun _ => envSig),
          provisioningProfile := (provProfileOpt.orElse (fun _ => envProf)).map System.FilePath.mk,
          packageFormat := some "ipa"
        }
        return 1
      | "aab" =>
        let envKs ← IO.getEnv "LAKEPORT_ANDROID_KEYSTORE"
        let envAlias ← IO.getEnv "LAKEPORT_ANDROID_KEY_ALIAS"
        let envSp ← match keystorePassEnvOpt with
          | some name => IO.getEnv name
          | none => IO.getEnv "LAKEPORT_ANDROID_STORE_PASSWORD"
        let envKp ← match keyPassEnvOpt with
          | some name => IO.getEnv name
          | none => IO.getEnv "LAKEPORT_ANDROID_KEY_PASSWORD"
        ApkPackager.validateAndroidPackageFormat {
          appName := nameOpt.getD "app", applicationId := bundleIdOpt.getD "dev.lakeport.app",
          title := titleOpt.getD "App", lpcss := "",
          outApk := System.FilePath.mk (outOpt.getD "out.aab"),
          release := true, distribute := distribute,
          releaseKeystore := (keystoreOpt.orElse (fun _ => envKs)).map System.FilePath.mk,
          releaseKeyAlias := keyAliasOpt.orElse (fun _ => envAlias),
          releaseStorePassword := envSp,
          releaseKeyPassword := envKp,
          packageFormat := some "aab"
        }
        return 1
      | "deb" | "tarball" | "appdir" =>
        let some outPath := outOpt | throw <| IO.userError "missing required --out <path>"
        let some binPath := binaryOpt | throw <| IO.userError "missing required --binary <elf-path>"
        let some lpcssPath := lpcssOpt | throw <| IO.userError "missing required --lpcss <bundle.lpcss>"
        let some iconPath := iconOpt | throw <| IO.userError "missing required --icon <icon.png|icon.svg>"
        let some appName := nameOpt | throw <| IO.userError "missing required --name <app-name>"
        let some bundleId := bundleIdOpt | throw <| IO.userError "missing required --bundle-id <reverse-dns>"
        let some ver := verOpt | throw <| IO.userError "missing required --version <version>"
        let some title := titleOpt | throw <| IO.userError "missing required --title <title>"
        let some desc := descOpt | throw <| IO.userError "missing required --description <description>"
        let envLinuxSigner ← IO.getEnv "LAKEPORT_LINUX_SIGNER"
        let ps : DesktopPackager.LinuxPackageSpec := {
          appName := appName
          bundleId := bundleId
          title := title
          version := ver
          description := desc
          maintainer := maintOpt
          categories := catsOpt.getD "Utility;"
          binaryPath := System.FilePath.mk binPath
          lpcssPath := System.FilePath.mk lpcssPath
          iconPath := System.FilePath.mk iconPath
          appJsonPath := appJsonOpt.map System.FilePath.mk
          fontsDir := fontsDirOpt.map System.FilePath.mk
          assetsDir := assetsDirOpt.map System.FilePath.mk
          outPath := System.FilePath.mk outPath
          distribute := distribute
          linuxSigner := linuxSignerOpt.orElse (fun _ => envLinuxSigner)
        }
        let receipt ← match fmt with
          | "deb" => DesktopPackager.packageLinuxDeb ps
          | "tarball" => DesktopPackager.packageLinuxTarball ps (emitTarball := true)
          | _ => DesktopPackager.packageLinuxTarball ps (emitTarball := false)
        if jsonOut then
          IO.println (receipt.pretty 2)
        else
          IO.println s!"lakeport package {fmt}: ok -> {outPath}"
        return 0
      | _ =>
        IO.eprintln s!"lakeport package: unsupported format '{fmt}'"
        return 2
    catch e =>
      IO.eprintln s!"lakeport package {fmt}: error: {e}"
      return 1

private def runInitCmd (args : List String) : IO UInt32 :=
  Init.runWithSetup args fun targets => do
    let report ← Doctor.runChecks targets
    let coreNeedsSetup := report.checks.any fun c =>
      c.target == "core" && (c.status == .missing || c.status == .fail)
    let mut neededTargets : Array String := #[]
    for t in targets do
      let tNeedsSetup := report.checks.any fun c =>
        c.target == t && (c.status == .missing || c.status == .fail) && c.autoFixable
      if tNeedsSetup && !neededTargets.contains t then
        neededTargets := neededTargets.push t
    if coreNeedsSetup then
      if targets.contains "web" && !neededTargets.contains "web" then
        neededTargets := #["web"] ++ neededTargets
      else if neededTargets.isEmpty then
        neededTargets := if targets.isEmpty then #["web"] else targets
    if neededTargets.isEmpty then
      return 0
    let listStr := ", ".intercalate neededTargets.toList
    IO.println ""
    IO.println s!"Bootstrapping missing Lakeport toolchains ({listStr})..."
    Setup.runSetup { targets := neededTargets, jsonOut := false }

private def runInternalCmd (args : List String) : IO UInt32 := do
  match args with
  | "android-framework" :: rest =>
    let mut abiOpt : Option String := none
    let mut closureOpt : Option String := none
    let mut outOpt : Option String := none
    let mut rtOpt : Option String := none
    let mut ndkOpt : Option String := none
    let mut receiptOpt : Option String := none
    let mut minSdk : Nat := 24
    let mut cur := rest
    while !cur.isEmpty do
      match cur with
      | "--help" :: _ | "-h" :: _ =>
        IO.println "Usage: lakeport internal android-framework --abi <arm64-v8a|x86_64> --closure <dir> --out <file.a> [--android-runtime <dir>] [--ndk <dir>] [--min-sdk N] [--receipt FILE]"
        return 0
      | "--abi" :: v :: tl => abiOpt := some v; cur := tl
      | "--closure" :: v :: tl => closureOpt := some v; cur := tl
      | "--out" :: v :: tl => outOpt := some v; cur := tl
      | "--android-runtime" :: v :: tl => rtOpt := some v; cur := tl
      | "--ndk" :: v :: tl => ndkOpt := some v; cur := tl
      | "--receipt" :: v :: tl => receiptOpt := some v; cur := tl
      | "--min-sdk" :: v :: tl =>
        match v.toNat? with
        | some n => minSdk := n; cur := tl
        | none =>
          IO.eprintln s!"lakeport internal android-framework: invalid --min-sdk '{v}'"
          return 2
      | hd :: tl =>
        if hd.startsWith "--abi=" then abiOpt := some (strDrop hd 6); cur := tl
        else if hd.startsWith "--closure=" then closureOpt := some (strDrop hd 10); cur := tl
        else if hd.startsWith "--out=" then outOpt := some (strDrop hd 6); cur := tl
        else if hd.startsWith "--android-runtime=" then rtOpt := some (strDrop hd 18); cur := tl
        else if hd.startsWith "--ndk=" then ndkOpt := some (strDrop hd 6); cur := tl
        else if hd.startsWith "--receipt=" then receiptOpt := some (strDrop hd 10); cur := tl
        else if hd.startsWith "--min-sdk=" then
          match (strDrop hd 10).toNat? with
          | some n => minSdk := n; cur := tl
          | none =>
            IO.eprintln s!"lakeport internal android-framework: invalid {hd}"
            return 2
        else
          IO.eprintln s!"lakeport internal android-framework: unknown option '{hd}'"
          return 2
      | [] => break
    let some abi := abiOpt | do
      IO.eprintln "lakeport internal android-framework: missing required --abi <arm64-v8a|x86_64>"
      return 2
    let some closureDir := closureOpt | do
      IO.eprintln "lakeport internal android-framework: missing required --closure <dir>"
      return 2
    let some outPath := outOpt | do
      IO.eprintln "lakeport internal android-framework: missing required --out <file.a>"
      return 2
    try
      let receipt ← ApkPackager.buildAndroidFrameworkArchive
        abi
        (System.FilePath.mk closureDir)
        (System.FilePath.mk outPath)
        (rtOpt.map System.FilePath.mk)
        (ndkOpt.map System.FilePath.mk)
        minSdk
        (receiptOpt.map System.FilePath.mk)
      let sha := (receipt.getObjValAs? String "archive_sha256").toOption.getD ""
      let cnt := (receipt.getObjValAs? Nat "object_count").toOption.getD 0
      IO.println s!"lakeport internal android-framework ({abi}): ok -> {outPath} ({cnt} objects, sha256={sha})"
      return 0
    catch e =>
      IO.eprintln s!"lakeport internal android-framework: error: {e}"
      return 1
  | _ =>
    IO.eprintln "Usage: lakeport internal android-framework --abi <arm64-v8a|x86_64> --closure <dir> --out <file.a>"
    return 2

def runCli (args : List String) : IO UInt32 := do
  match args with
  | [] | ["--help"] | ["-h"] | ["help"] =>
    IO.println usageText
    pure 0
  | ["--version"] | ["-V"] | ["version"] =>
    IO.println "lakeport 1.0.0 (Lean 4.35.0 native)"
    pure 0
  | ["--dump-tsx-schema"] | ["dump-tsx-schema"] =>
    IO.println (LpTsx.dumpTsxSchemaJson.pretty 2)
    pure 0
  | "check" :: rest => runCheckCmd rest
  | "build" :: rest => runBuildCmd rest
  | "package" :: rest => runPackageCmd rest
  | "internal" :: rest => runInternalCmd rest
  | "size" :: rest => SizeReport.runSizeCmd rest
  | "prepare-native" :: rest => runPrepareNativeCmd rest
  | "compile-lpcss" :: rest => runCompileLpcssCmd rest
  | "inspect-lpcss" :: rest => runInspectLpcssCmd rest
  | "api-check" :: rest => runApiCheckCmd rest
  | "dev" :: rest => runDevOrServeCmd true rest
  | "mcp" :: rest => runMcpCmd rest
  | "serve" :: rest => runDevOrServeCmd false rest
  | "doctor" :: rest => runDoctorCmd rest
  | "setup" :: rest => Setup.run rest
  | "upgrade" :: rest => SelfUpdate.runUpgrade rest
  | "rollback" :: rest => SelfUpdate.runRollback rest
  | "verify-stage3b" :: rest => runVerifyStage3bCmd rest
  | "init" :: rest => runInitCmd rest
  | "test" :: rest => runTestCmd rest
  | "__proof-audit" :: rest => Build.ProofAudit.runAuditSubcommand rest
  | unknown :: _ =>
    IO.eprintln s!"lakeport: unknown subcommand '{unknown}'\n"
    IO.eprintln usageText
    pure 2

end LakeportCli.Cli
