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
import LakeportCli.Progress
import LakeportCli.Pipeline
import LakeportCli.Build
import LakeportCli.Reachability
import LakeportCli.CheckDaemon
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
  "  lakeport check <project-dir> [--target web|android|ios|macos|linux|windows] [--watch] [--daemon] [--no-daemon]\n" ++
  "                 [--fast] [--emit-c] [--no-precheck] [--no-reachability] [--fail-on-unused] [--include-deps]\n" ++
  "                 [--exclude-symbol SYM] [--exclude-module MOD] [--diagnostics-json FILE] [--reachability-json FILE] [--progress=text|json]\n" ++
  "  lakeport build <web|android|ios|macos|linux|windows> <project-dir> [--release] [--distribute] [--package deb|tarball|appdir|dmg|ipa|msix|aab] [--ssg|--spa] [--split|--no-split] [--size-max] [--no-lto] [--install-udid UDID] [--diagnostics-json FILE] [--progress=text|json]\n" ++
  "                 [--keystore FILE --key-alias ALIAS --keystore-password-env ENV --key-password-env ENV]\n" ++
  "                 [--signing-identity ID] [--provisioning-profile FILE] [--team-id TEAM]\n" ++
  "      --release       -Oz/LTO/gc-sections (web: Emscripten's Binaryen -Oz + strip); Android/iOS/macOS --release use your signing flags when given, else debug-key/ad-hoc signing (reported; not distributable)\n" ++
  "      --size-max      web only: add a second Binaryen -Oz pass (~0.2–0.5% smaller wasm, ~10 s slower; implied by --distribute)\n" ++
  "      --no-lto        web --release only: build without -flto (explicit; LTO is never dropped automatically)\n" ++
  "      --distribute    verified production distribution (implies --release); fails closed unless real signing credentials/profiles are configured\n" ++
  "      --package FMT   emit OS package format (linux: deb|tarball|appdir; macos: dmg; ios: ipa; windows: msix; android: aab); fails closed on missing metadata/icon/tools/signing\n" ++
  "      --ssg/--spa     web only: override [lakeport.web].mode (ssg = build-time multi-entry pre-render, zero SSR)\n" ++
  "      --split/--no-split  web only: enable/disable Binaryen wasm-split multi-chunk code splitting\n" ++
  "      --progress=MODE progress output mode (text|json; json emits lakeport.progress/1 NDJSON on stderr; also LAKEPORT_PROGRESS=json)\n" ++
  "  lakeport internal android-framework --abi <arm64-v8a|x86_64> --closure <dir> --out <file.a> [--android-runtime <dir>] [--ndk <dir>] [--min-sdk N] [--receipt FILE]\n" ++
  "  lakeport package <deb|tarball|appdir|dmg|ipa|msix|aab> [--binary FILE] [--lpcss FILE] [--icon FILE] [--name NAME] [--bundle-id ID] [--version VER] [--title TITLE] [--description DESC] [--maintainer MAINT] --out PATH [--distribute]\n" ++
  "  lakeport size <project-dir> [--target web|linux|android|macos|ios|all] [--json] [--top N] [--budget-kb N]\n" ++
  "  lakeport prepare-native <project-dir> --target <android|ios|macos|linux|windows> [--diagnostics-json FILE] [--progress=text|json]\n" ++
  "  lakeport compile-lpcss <in.css> <out.lpcss> [--json <rules.json>]\n" ++
  "  lakeport inspect-lpcss <file.lpcss>\n" ++
  "  lakeport api-check <dex-or-apk> <api-versions.xml> <dexdump> <min-sdk> [activity.java]\n" ++
  "  lakeport dev <project-dir> [--platform web|linux|windows|android|macos|ios] [--port PORT] [--host HOST] [--no-mcp] [--ready-port-file FILE]\n" ++
  "  lakeport docs [<slug> | search <query> | api <Name>] [--json]\n" ++
  "      Offline cookbook (`lakeport docs <slug>`), chapters, search, and generated Lean API reference (`lakeport docs api StyledApp.profile`)\n" ++
  "  lakeport mcp [--project <dir>] [--url <http://.../_lakeport/mcp>]\n" ++
  "  lakeport serve <dir> [--port PORT] [--host HOST] [--ready-port-file FILE]\n" ++
  "  lakeport verify-stage3b [--no-node] [--no-stage3] [--strict]\n" ++
  "  lakeport test [<project-dir>] [--target web|android|ios|macos|linux|windows] [-k PATTERN] [--progress=text|json]\n" ++
  "  lakeport test --framework [-k PATTERN] [--progress=text|json]\n" ++
  "  lakeport --dump-tsx-schema\n"

private def enrichDiagWithHint (d : Diag) : Diag :=
  match d.hint with
  | some _ => d
  | none => { d with hint := LpTsx.diagHintText? d.message #[] }

private def emitDiags (diags : Array Diag) (jsonOutOpt : Option String) (phase : String := "build") : IO Unit := do
  let jsonProg ← Progress.isJsonMode
  let enriched := diags.map enrichDiagWithHint
  for d in enriched do
    if jsonProg then
      Progress.emitDiagnostic phase d
    else
      IO.eprintln d.format
  if let some p := jsonOutOpt then
    if !p.isEmpty then
      let arr := Lean.Json.arr (enriched.map Diag.toJson)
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

private def handleBuildResult (cmd : String) (cmdLabel : String) (t0 : UInt64) (diagJsonOpt : Option String)
    (res : Except CliError Build.BuildResult) (onSuccess : Build.BuildResult → IO (Option String × Option String)) : IO UInt32 := do
  let jsonProg ← Progress.isJsonMode
  match res with
  | .ok br =>
    emitDiags br.diags diagJsonOpt cmd
    let (outPath, repPath) ← onSuccess br
    Progress.emitDone true outPath repPath
    pure 0
  | .error (.buildFailed diags phase) =>
    emitDiags diags diagJsonOpt phase
    let t1 ← Ffi.nowMs
    let errCount := (diags.filter (·.severity == "error")).size
    if !jsonProg then
      IO.eprintln s!"lakeport {cmd}: FAILED in {phase} ({errCount} error(s))"
    Progress.printlnFlushed s!"lakeport {cmdLabel}: failed in {phase} ({errCount} error(s), {fmtElapsed t0 t1})"
    Progress.emitDone false none none (some phase) (some s!"{phase} failed ({errCount} error(s))")
    pure 1
  | .error (.lockTimeout msg) =>
    let t1 ← Ffi.nowMs
    if jsonProg then
      Progress.emitDiagnostic "flock" { file := "compile-lock", line := 1, col := 1, message := msg, code := "compile-lock-timeout", severity := "error" }
    else
      IO.eprintln s!"lakeport {cmd}: {msg}"
    Progress.printlnFlushed s!"lakeport {cmdLabel}: blocked ({msg}, {fmtElapsed t0 t1})"
    Progress.emitDone false none none (some "flock") (some msg)
    pure 75
  | .error e =>
    let t1 ← Ffi.nowMs
    let msg := toString e
    let hint? := LpTsx.diagHintText? msg #[]
    if jsonProg then
      Progress.emitDiagnostic cmd { file := cmd, line := 1, col := 1, message := msg, code := cmd, severity := "error", hint := hint? }
    else
      IO.eprintln s!"lakeport: error: {msg}"
      if let some h := hint? then
        IO.eprintln s!"  hint: {h}"
    Progress.printlnFlushed s!"lakeport {cmdLabel}: failed ({e}, {fmtElapsed t0 t1})"
    Progress.emitDone false none none (some cmd) (some e.toString)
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
  let mut progressFlag : Option Progress.ProgressMode := none
  let mut watchMode := false
  let mut daemonMode := false
  let mut noDaemon := false
  let mut fastIncremental := false
  let mut emitC := false
  let mut stopFlagFile : Option System.FilePath := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      IO.println usageText
      return 0
    | "--watch" :: tl | "-w" :: tl =>
      watchMode := true
      rest := tl
    | "--daemon" :: tl =>
      daemonMode := true
      rest := tl
    | "--no-daemon" :: tl =>
      noDaemon := true
      rest := tl
    | "--fast" :: tl | "--incremental" :: tl =>
      fastIncremental := true
      rest := tl
    | "--emit-c" :: tl =>
      emitC := true
      rest := tl
    | "--stop-flag-file" :: v :: tl =>
      stopFlagFile := some (System.FilePath.mk v)
      rest := tl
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
    | "--progress" :: v :: tl =>
      match Progress.parseProgressMode? v with
      | some m => progressFlag := some m; rest := tl
      | none => IO.eprintln s!"lakeport check: invalid --progress '{v}' (expected text|json)"; return 2
    | ["--progress"] =>
      IO.eprintln "lakeport check: missing value for --progress (expected text|json)"
      return 2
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
      else if hd.startsWith "--progress=" then
        let raw := strDrop hd 11
        match Progress.parseProgressMode? raw with
        | some m => progressFlag := some m; rest := tl
        | none => IO.eprintln s!"lakeport check: invalid --progress '{raw}' (expected text|json)"; return 2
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
      else if hd.startsWith "--stop-flag-file=" then
        stopFlagFile := some (System.FilePath.mk (strDrop hd 17))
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
  let progMode ← match ← Progress.resolveMode progressFlag with
    | .ok m => pure m
    | .error msg => IO.eprintln s!"lakeport check: {msg}"; return 2
  let projFp := System.FilePath.mk proj
  let req : CheckDaemon.CheckRequest := {
    projectDir := projFp
    target
    precheck
    runReachability
    failOnUnused
    includeDeps
    excludeSymbols
    excludeModules
    emitC
    fastIncremental
  }
  if watchMode || daemonMode then
    return ← CheckDaemon.runWatchOrDaemon req watchMode stopFlagFile

  let quietCheck := reachJson == some "-" || diagJson == some "-"
  let t0 ← Ffi.nowMs

  -- Reuse a live warm check daemon for `(projectRoot, target)` unless `--no-daemon` was specified.
  if !noDaemon then
    if let some dResp ← CheckDaemon.tryQueryCheckDaemon req then
      if !quietCheck then
        for ln in dResp.lines do
          IO.println ln
        (← IO.getStdout).flush
      if let some rJson := dResp.reachabilityJson then
        emitJsonFileOrStdout rJson reachJson
      emitDiags dResp.diags diagJson
      return dResp.exitCode

  let skipped := CheckDaemon.computeSkippedGates precheck runReachability false
  let skippedNote := CheckDaemon.formatSkippedGates skipped
  Progress.withSession "check" target progMode quietCheck (act := do
    let jsonProg := progMode == .json
    let res ← Build.checkProject projFp target precheck quietCheck emitC
    match res with
    | .error (.buildFailed diags phase) =>
      emitDiags diags diagJson phase
      let t1 ← Ffi.nowMs
      let errCount := (diags.filter (·.severity == "error")).size
      if !jsonProg then
        IO.eprintln s!"lakeport check: FAILED in {phase} ({errCount} error(s){skippedNote})"
      if !quietCheck then
        Progress.printlnFlushed s!"lakeport check: failed in {phase} ({errCount} error(s), {fmtElapsed t0 t1}{skippedNote})"
      Progress.emitDone false none none (some phase) (some s!"{phase} failed ({errCount} error(s))")
      return 1
    | .error (.lockTimeout msg) =>
      let t1 ← Ffi.nowMs
      if jsonProg then
        Progress.emitDiagnostic "flock" { file := "compile-lock", line := 1, col := 1, message := msg, code := "compile-lock-timeout", severity := "error" }
      else
        IO.eprintln s!"lakeport check: {msg}"
      if !quietCheck then
        Progress.printlnFlushed s!"lakeport check: blocked ({msg}, {fmtElapsed t0 t1})"
      Progress.emitDone false none none (some "flock") (some msg)
      return 75
    | .error e =>
      let t1 ← Ffi.nowMs
      if jsonProg then
        Progress.emitDiagnostic "check" { file := "check", line := 1, col := 1, message := e.toString, code := "check", severity := "error" }
      else
        IO.eprintln s!"lakeport: error: {e}"
      if !quietCheck then
        Progress.printlnFlushed s!"lakeport check: failed ({e}, {fmtElapsed t0 t1})"
      Progress.emitDone false none none (some "check") (some e.toString)
      return 2
    | .ok br =>
      let mut allDiags := br.diags
      let mut reachNote := ""
      let mut unusedFound := false
      let mut timings := br.phaseTimings
      if runReachability then
        let tReach0 ← Ffi.nowMs
        Progress.phaseStart "reachability"
        let rOpts : Reachability.ReachabilityOptions := {
          target
          ensureCompiled := false
          includeDeps
          excludeSymbols
          excludeModules
        }
        match ← Progress.withWorkHeartbeat "reachability" "reachability" "" (Reachability.analyzeReachability projFp rOpts) with
        | .ok (rJson, rDiags) =>
          let reachMs := ((← Ffi.nowMs) - tReach0).toNat
          let reachDetail := if rDiags.isEmpty then "0 unused" else s!"{rDiags.size} warning(s)"
          Progress.phaseEnd "reachability" true reachMs reachDetail
          timings := timings.push { phase := "reachability", durationMs := reachMs, detail := reachDetail }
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
          let reachMs := ((← Ffi.nowMs) - tReach0).toNat
          Progress.phaseEnd "reachability" false reachMs re
          if jsonProg then
            Progress.emitDiagnostic "reachability" { file := "reachability", line := 1, col := 1, message := re, code := "reachability", severity := "warning" }
          else
            IO.eprintln s!"lakeport check: reachability warning: {re}"
      emitDiags allDiags diagJson "check"
      let t1 ← Ffi.nowMs
      if !quietCheck && !timings.isEmpty then
        Progress.printlnFlushed (Pipeline.formatPhaseReport timings)
      if failOnUnused && unusedFound then
        if !jsonProg then
          IO.eprintln s!"lakeport check: FAILED (--fail-on-unused: {br.order.size} modules{reachNote}, {fmtElapsed t0 t1}{skippedNote})"
        if !quietCheck then
          Progress.printlnFlushed s!"lakeport check: failed (--fail-on-unused: {br.order.size} modules{reachNote}, {fmtElapsed t0 t1})"
        Progress.emitDone false (some br.app.root.toString) none (some "reachability") (some "unused declarations found")
        return 1
      if !quietCheck then
        Progress.printlnFlushed s!"lakeport check: ok ({br.order.size} modules{reachNote}, {fmtElapsed t0 t1}{skippedNote}) -> {br.app.root}"
      Progress.emitDone true (some br.app.root.toString) none
      return 0)

private def runBuildCmd (args : List String) : IO UInt32 := do
  let opts ← match Build.parseBuildCliArgs args with
    | .help =>
      IO.println usageText
      return 0
    | .err msg =>
      IO.eprintln msg
      return 2
    | .ok o => pure o

  let progMode ← match ← Progress.resolveMode opts.progressMode with
    | .ok m => pure m
    | .error msg => IO.eprintln s!"lakeport build: {msg}"; return 2

  let target := opts.target
  let projFp := System.FilePath.mk opts.projectDir
  let profile := if opts.distribute then "distribute" else if opts.release then "release" else "debug"
  let cmdLabel := s!"build {target} ({profile})"
  let t0 ← Ffi.nowMs

  Progress.withSession "build" target progMode false (act := do
    let manifestPath (br : Build.BuildResult) : Option String :=
      some ((br.app.root / ".lakeport/build" / target / "build-manifest.json").toString)
    match target with
    | "web" =>
      let res ← Build.buildWeb projFp none false opts.release opts.modeOpt (splitOverride := opts.splitOpt)
        (sizeMax := opts.sizeMax || opts.distribute) (noLto := opts.noLto)
      handleBuildResult "build" cmdLabel t0 opts.diagJson res fun br => do
        let t1 ← Ffi.nowMs
        let ssgNote := if br.ssgRoutes > 0 then s!", ssg {br.ssgRoutes} route(s)" else ""
        let profileLabel := if opts.release && !br.ltoEnabled then s!"{profile}, lto=off" else profile
        Progress.printlnFlushed s!"lakeport build web ({profileLabel}): ok -> {br.distDir} (wasm {br.wasmBytes} bytes, gzip {br.wasmGzipBytes} bytes, obj cache {br.objCacheHits} hit/{br.objCacheMisses} miss{ssgNote}, {fmtElapsed t0 t1})"
        return (some br.distDir.toString, manifestPath br)
    | "android" =>
      let res ← Build.buildAndroid projFp false opts.release
        (distribute := opts.distribute) (packageFormat := opts.packageFormat)
        (keystoreOpt := opts.keystore) (keyAliasOpt := opts.keyAlias)
        (keystorePasswordEnvOpt := opts.keystorePasswordEnv) (keyPasswordEnvOpt := opts.keyPasswordEnv)
      handleBuildResult "build" cmdLabel t0 opts.diagJson res fun br => do
        let t1 ← Ffi.nowMs
        let apkP := br.apkPath.getD (br.distDir / s!"{br.app.name}.apk")
        Progress.printlnFlushed s!"lakeport build android ({profile}): ok -> {apkP} ({br.apkBytes} bytes, signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
        return (some apkP.toString, manifestPath br)
    | "ios" =>
      let res ← Build.buildIos projFp opts.installUdid false opts.release
        (distribute := opts.distribute) (packageFormat := opts.packageFormat)
        (signingIdentityOpt := opts.signingIdentity)
        (provisioningProfileOpt := opts.provisioningProfile)
        (teamIdOpt := opts.teamId)
      handleBuildResult "build" cmdLabel t0 opts.diagJson res fun br => do
        let t1 ← Ffi.nowMs
        let appP := br.appBundlePath.getD (br.distDir / s!"{br.app.name}.app")
        Progress.printlnFlushed s!"lakeport build ios ({profile}): ok -> {appP} (signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
        return (some appP.toString, manifestPath br)
    | "macos" =>
      let res ← Build.buildMacos projFp false opts.release
        (distribute := opts.distribute) (packageFormat := opts.packageFormat)
        (signingIdentityOpt := opts.signingIdentity)
        (provisioningProfileOpt := opts.provisioningProfile)
        (teamIdOpt := opts.teamId)
      handleBuildResult "build" cmdLabel t0 opts.diagJson res fun br => do
        let t1 ← Ffi.nowMs
        let appP := br.appBundlePath.getD (br.distDir / s!"{br.app.name}.app")
        Progress.printlnFlushed s!"lakeport build macos ({profile}): ok -> {appP} (signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
        return (some appP.toString, manifestPath br)
    | "linux" =>
      let res ← Build.buildLinux projFp false opts.release (distribute := opts.distribute) (packageFormat := opts.packageFormat)
      handleBuildResult "build" cmdLabel t0 opts.diagJson res fun br => do
        let t1 ← Ffi.nowMs
        let binP := br.linuxBinPath.getD (br.distDir / br.app.name)
        let pkgSuffix := match br.packageArtifactPath with
          | some p => s!", package={p} ({br.packageArtifactBytes} bytes)"
          | none => ""
        Progress.printlnFlushed s!"lakeport build linux ({profile}): ok -> {binP} (signing={br.signingStatus}, distributionVerified={br.distributionVerified}{pkgSuffix}, {fmtElapsed t0 t1})"
        let outP := (br.packageArtifactPath.getD binP).toString
        return (some outP, manifestPath br)
    | "windows" =>
      let res ← Build.buildWindows projFp false opts.release (distribute := opts.distribute)
        (packageFormat := opts.packageFormat)
        (certOpt := opts.cert) (certPasswordEnvOpt := opts.certPasswordEnv)
      handleBuildResult "build" cmdLabel t0 opts.diagJson res fun br => do
        let t1 ← Ffi.nowMs
        let exeP := br.windowsExePath.getD (br.distDir / s!"{br.app.name}.exe")
        Progress.printlnFlushed s!"lakeport build windows ({profile}): ok -> {exeP} ({br.windowsExeBytes} bytes, signing={br.signingStatus}, distributionVerified={br.distributionVerified}, {fmtElapsed t0 t1})"
        return (some exeP.toString, manifestPath br)
    | _ =>
      IO.eprintln s!"lakeport build: invalid target '{target}' (expected web|android|ios|macos|linux|windows)"
      pure 2)

private def runPrepareNativeCmd (args : List String) : IO UInt32 := do
  let mut projectOpt : Option String := none
  let mut targetOpt : Option String := none
  let mut diagJson : Option String := none
  let mut progressFlag : Option Progress.ProgressMode := none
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
    | "--progress" :: v :: tl =>
      match Progress.parseProgressMode? v with
      | some m => progressFlag := some m; rest := tl
      | none => IO.eprintln s!"lakeport prepare-native: invalid --progress '{v}' (expected text|json)"; return 2
    | ["--progress"] =>
      IO.eprintln "lakeport prepare-native: missing value for --progress (expected text|json)"
      return 2
    | hd :: tl =>
      if hd.startsWith "--target=" then
        targetOpt := some (strDrop hd 9)
        rest := tl
      else if hd.startsWith "--diagnostics-json=" then
        diagJson := some (strDrop hd 19)
        rest := tl
      else if hd.startsWith "--progress=" then
        let raw := strDrop hd 11
        match Progress.parseProgressMode? raw with
        | some m => progressFlag := some m; rest := tl
        | none => IO.eprintln s!"lakeport prepare-native: invalid --progress '{raw}' (expected text|json)"; return 2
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
  let progMode ← match ← Progress.resolveMode progressFlag with
    | .ok m => pure m
    | .error msg => IO.eprintln s!"lakeport prepare-native: {msg}"; return 2
  let t0 ← Ffi.nowMs
  Progress.withSession "prepare-native" target progMode false (act := do
    let res ← Build.prepareNative (System.FilePath.mk proj) target
    handleBuildResult "prepare-native" s!"prepare-native {target}" t0 diagJson res fun br => do
      let t1 ← Ffi.nowMs
      let natDir := br.nativeDir.getD (br.app.root / ".lakeport/native" / target)
      let repPath := (br.app.root / ".lakeport/build" / target / "build-manifest.json").toString
      Progress.printlnFlushed s!"lakeport prepare-native {target}: ok -> {natDir} ({br.nativeSourcesCount} C sources), {br.distDir}/bundle.lpcss ({fmtElapsed t0 t1})"
      return (some natDir.toString, some repPath))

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

private def runUserProjectTests (projFp : System.FilePath) (target : String) (patOpt : Option String)
    (progMode : Progress.ProgressMode := .text) : IO UInt32 := do
  let t0 ← Ffi.nowMs
  Progress.withSession "test" target progMode false (act := do
    let jsonProg := progMode == .json
    let res ← Build.checkProject projFp target true false
    match res with
    | .error (.buildFailed diags phase) =>
      emitDiags diags none phase
      let t1 ← Ffi.nowMs
      let errCount := (diags.filter (·.severity == "error")).size
      if !jsonProg then
        IO.eprintln s!"lakeport test: FAILED type-checking project in {phase} ({errCount} error(s))"
      Progress.printlnFlushed s!"lakeport test: failed in {phase} ({errCount} error(s), {fmtElapsed t0 t1})"
      Progress.emitDone false none none (some phase) (some s!"type-check failed in {phase} ({errCount} error(s))")
      return 1
    | .error (.lockTimeout msg) =>
      let t1 ← Ffi.nowMs
      if jsonProg then
        Progress.emitDiagnostic "flock" { file := "compile-lock", line := 1, col := 1, message := msg, code := "compile-lock-timeout", severity := "error" }
      else
        IO.eprintln s!"lakeport test: {msg}"
      Progress.printlnFlushed s!"lakeport test: blocked ({msg}, {fmtElapsed t0 t1})"
      Progress.emitDone false none none (some "flock") (some msg)
      return 75
    | .error e =>
      let t1 ← Ffi.nowMs
      if jsonProg then
        Progress.emitDiagnostic "test" { file := "test", line := 1, col := 1, message := e.toString, code := "test", severity := "error" }
      else
        IO.eprintln s!"lakeport test: error: {e}"
      Progress.printlnFlushed s!"lakeport test: failed ({e}, {fmtElapsed t0 t1})"
      Progress.emitDone false none none (some "test") (some e.toString)
      return 2
    | .ok br =>
      emitDiags br.diags none "check"
      let testFiles ← collectLeanTestFiles br.app.root patOpt
      let mut passed : Nat := 0
      let mut failed : Nat := 0
      let tTest0 ← Ffi.nowMs
      Progress.phaseStart "test" s!"{testFiles.size} test file(s)"
      if !testFiles.isEmpty then
        let oleanDir := br.app.root / ".lakeport/build" / target / "olean"
        let legacyOleanDir := br.app.root / ".lakeport/build/olean"
        let mut leanPaths : Array String := #[oleanDir.toString]
        if ← legacyOleanDir.pathExists then
          leanPaths := leanPaths.push legacyOleanDir.toString
        if ← Toolchain.oleanBaseSource.pathExists then
          leanPaths := leanPaths.push Toolchain.oleanBaseSource.toString
        let existingLp := (← IO.getEnv "LEAN_PATH").getD ""
        if !existingLp.isEmpty then
          leanPaths := leanPaths.push existingLp
        let sep := if System.Platform.isWindows then ";" else ":"
        let lpEnv := sep.intercalate leanPaths.toList
        for tf in testFiles do
          let disp ← Build.relDisplay tf
          let r ← Progress.runProcessWithHeartbeat "test" "lean" disp {
            cmd := Toolchain.leanBin.toString
            args := #["--run", tf.toString]
            cwd := some br.app.root
            env := #[("LEAN_PATH", some lpEnv)]
          }
          if r.exitCode == 0 then
            passed := passed + 1
            Progress.printlnFlushed s!"  PASS  {disp}"
          else
            failed := failed + 1
            if jsonProg then
              let detail := strTrim (r.stderr ++ "\n" ++ r.stdout)
              Progress.emitDiagnostic "test" { file := disp, line := 1, col := 1, message := s!"test exited {r.exitCode}: {detail}", code := "test", severity := "error" }
            else
              IO.eprintln s!"  FAIL  {disp} (exit {r.exitCode})"
              if !r.stdout.isEmpty then IO.eprintln r.stdout
              if !r.stderr.isEmpty then IO.eprintln r.stderr
      let testMs := ((← Ffi.nowMs) - tTest0).toNat
      Progress.phaseEnd "test" (failed == 0) testMs s!"{passed} passed, {failed} failed"
      let t1 ← Ffi.nowMs
      let timings := br.phaseTimings.push { phase := "test", durationMs := testMs, detail := s!"{passed} passed, {failed} failed" }
      Progress.printlnFlushed (Pipeline.formatPhaseReport timings)
      if failed > 0 then
        if !jsonProg then
          IO.eprintln s!"lakeport test: FAILED ({passed} passed, {failed} failed, {br.order.size} module(s) checked, {fmtElapsed t0 t1})"
        Progress.printlnFlushed s!"lakeport test: failed ({passed} passed, {failed} failed, {br.order.size} module(s) checked, {fmtElapsed t0 t1})"
        Progress.emitDone false (some br.app.root.toString) none (some "test") (some s!"{failed} test file(s) failed")
        return 1
      Progress.printlnFlushed s!"lakeport test: ok ({br.order.size} module(s) verified, {passed} test file(s) passed, {fmtElapsed t0 t1}) -> {br.app.root}"
      Progress.emitDone true (some br.app.root.toString) none
      return 0)

private def runTestCmd (args : List String) : IO UInt32 := do
  let mut patOpt : Option String := none
  let mut frameworkMode := false
  let mut projectOpt : Option String := none
  let mut target := "web"
  let mut progressFlag : Option Progress.ProgressMode := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ => IO.println usageText; return 0
    | "--framework" :: tl | "--compiler" :: tl => frameworkMode := true; rest := tl
    | "-k" :: p :: tl => patOpt := some p; rest := tl
    | "--target" :: v :: tl => target := v; rest := tl
    | "--progress" :: v :: tl =>
      match Progress.parseProgressMode? v with
      | some m => progressFlag := some m; rest := tl
      | none => IO.eprintln s!"lakeport test: invalid --progress '{v}' (expected text|json)"; return 2
    | ["--progress"] =>
      IO.eprintln "lakeport test: missing value for --progress (expected text|json)"
      return 2
    | hd :: tl =>
      if hd.startsWith "--target=" then
        target := strDrop hd 9
        rest := tl
      else if hd.startsWith "--progress=" then
        let raw := strDrop hd 11
        match Progress.parseProgressMode? raw with
        | some m => progressFlag := some m; rest := tl
        | none => IO.eprintln s!"lakeport test: invalid --progress '{raw}' (expected text|json)"; return 2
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
  let progMode ← match ← Progress.resolveMode progressFlag with
    | .ok m => pure m
    | .error msg => IO.eprintln s!"lakeport test: {msg}"; return 2
  if frameworkMode then
    return ← Progress.withSession "test" "framework" progMode false (act := TestCompiler.runAllTests patOpt)
  match projectOpt with
  | some p =>
    return ← runUserProjectTests (System.FilePath.mk p) target patOpt progMode
  | none =>
    let cwd ← IO.currentDir
    let isMono ← isLakeportMonorepoDir cwd
    let hasManifest ← hasUserProjectManifest cwd
    if hasManifest && !isMono then
      return ← runUserProjectTests cwd target patOpt progMode
    else if isMono then
      return ← Progress.withSession "test" "framework" progMode false (act := TestCompiler.runAllTests patOpt)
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
  try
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
    | "docs" :: rest => Mcp.Docs.runDocsCmd rest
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
    | "__test-lock-run-em" :: rest =>
      let res ← Toolchain.runEm Toolchain.emccBin rest.toArray
      if !res.stdout.isEmpty then IO.print res.stdout
      if !res.stderr.isEmpty then IO.eprint res.stderr
      pure res.exitCode
    | unknown :: _ =>
      IO.eprintln s!"lakeport: unknown subcommand '{unknown}'\n"
      IO.eprintln usageText
      pure 2
  catch e =>
    if Toolchain.isLockTimeoutError e then
      if ← Progress.isJsonMode then
        Progress.emitDiagnostic "flock" { file := "compile-lock", line := 1, col := 1, message := e.toString, code := "compile-lock-timeout", severity := "error" }
        Progress.emitDone false none none (some "flock") (some e.toString)
      else
        IO.eprintln s!"lakeport: {e}"
      pure 75
    else
      throw e

end LakeportCli.Cli
