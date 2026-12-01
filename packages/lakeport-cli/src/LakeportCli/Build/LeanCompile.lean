import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import Lean.Parser.Module
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.WasmCache
import LakeportCli.CssParser
import LakeportCli.LpCss
import LakeportCli.Utilities
import LakeportCli.Toml
import LakeportCli.Project
import LakeportCli.LpTsx
import LakeportCli.WasmNatLit
import LakeportCli.Config
import LakeportCli.Assets
import LakeportCli.Tailwind
import LakeportCli.PluginHooks
import LakeportCli.Progress
import LakeportCli.Pipeline
import LakeportCli.Build.Common
import LakeportCli.Build.LeanScheduler
import LakeportCli.Build.ProofAudit

namespace LakeportCli.Build

private def isUpstreamLeanModule (modName : String) : Bool :=
  modName == "Init" || modName.startsWith "Init." ||
  modName == "Std" || modName.startsWith "Std." ||
  modName == "Lean" || modName.startsWith "Lean."

/-- Return `some rel` when `source` lies under `<realRepoDir>/packages/...` with no `..` traversal. -/
private def sdkPackagesRelPath? (repoReal? : Option System.FilePath) (source : System.FilePath) :
    Option String :=
  match repoReal? with
  | some rr =>
    let rrNorm := Toolchain.normSlashes rr.toString
    let pref := if rrNorm.endsWith "/" then rrNorm else rrNorm ++ "/"
    let s := Toolchain.normSlashes source.toString
    if (Toolchain.normPathForCompare s).startsWith (Toolchain.normPathForCompare pref) then
      let rel := strDrop s pref.length
      if rel.startsWith "packages/" && (rel.splitOn "..").length == 1 then
        some rel
      else
        none
    else
      none
  | none => none

/-- Match `recordedSource` strictly against a `packages/...` repo-relative path so arbitrary
    short suffixes or non-SDK paths can never satisfy a worktree path match. -/
private def recordedSourceMatchesSdkRel (recordedSource rel : String) : Bool :=
  if !rel.startsWith "packages/" || (rel.splitOn "..").length > 1 then
    false
  else
    -- Receipts record the producing host's path, with backslashes on Windows.
    let parts := (Toolchain.normSlashes recordedSource).splitOn "/packages/"
    if parts.length < 2 then
      false
    else
      let afterPackages := parts.getLast!
      afterPackages == strDrop rel "packages/".length

/-- Look up the recorded SHA-256 of an artifact in `row["artifacts"]` by exact key or canonical
    `realPath` match against `expectedPath`. -/
private def findReceiptArtifactSha (artifacts : Lean.Json) (exactKey : String)
    (expectedPath : System.FilePath) : IO (Option String) := do
  if let .ok sha := artifacts.getObjValAs? String exactKey then
    return some sha
  if !(← expectedPath.pathExists) then
    return none
  let targetReal? ← try some <$> IO.FS.realPath expectedPath catch _ => pure none
  match targetReal?, artifacts with
  | some targetReal, .obj kvs =>
    for (k, v) in kvs.toArray do
      if let some sha := v.getStr?.toOption then
        let kReal? ← try some <$> IO.FS.realPath k catch _ => pure none
        if kReal? == some targetReal then
          return some sha
    return none
  | _, _ => return none

private structure ParsedClosureReceipt where
  receiptPath  : String
  receiptSha   : String
  roots        : Array String
  archivesJson : Option Lean.Json
  rowMap       : Std.HashMap String Lean.Json

private initialize cachedClosureReceiptRef : IO.Ref (Option ParsedClosureReceipt) ← IO.mkRef none

private def loadParsedClosureReceipt (receiptPath : System.FilePath) : IO (Option ParsedClosureReceipt) := do
  if !(← receiptPath.pathExists) then
    return none
  let pStr := receiptPath.toString
  let receiptSha ← try Ffi.sha256File pStr catch _ => return none
  if let some cached ← cachedClosureReceiptRef.get then
    if cached.receiptPath == pStr && cached.receiptSha == receiptSha then
      return some cached
  let raw ← try IO.FS.readFile receiptPath catch _ => return none
  let receipt ← match Lean.Json.parse raw with
    | .ok j => pure j
    | .error _ => return none
  if (receipt.getObjValAs? String "schema").toOption != some "lakeport.current-runtime-closure/1" then
    return none
  let runtimeRows := (receipt.getObjValAs? (Array Lean.Json) "modules").toOption.getD #[]
  if runtimeRows.isEmpty then
    return none
  let roots := (receipt.getObjValAs? (Array String) "roots").toOption.getD #[]
  let mut rowMap : Std.HashMap String Lean.Json := {}
  for row in runtimeRows do
    if let some modName := (row.getObjValAs? String "module").toOption then
      if !modName.isEmpty then
        rowMap := rowMap.insert modName row
  if roots.isEmpty || !roots.all rowMap.contains then
    return none
  let archivesJson := (receipt.getObjVal? "archives").toOption
  let parsed : ParsedClosureReceipt := {
    receiptPath := pStr
    receiptSha
    roots
    archivesJson
    rowMap
  }
  -- Only cache if receipt.json did not change while we were reading/parsing it.
  let afterSha ← try Ffi.sha256File pStr catch _ => pure ""
  if afterSha == receiptSha then
    cachedClosureReceiptRef.set (some parsed)
  return some parsed

/-- Verify that a module row in `receipt["modules"]` has a matching `.olean` in `oleanBaseSource`,
    that every split-module companion recorded in `row["artifacts"]` (`.olean.private`,
    `.olean.server`, `.ir`, `.ir.sig`) exists and matches its SHA-256 on disk, and that NO
    unrecorded stray companion file exists on disk in `oleanBaseSource`. -/
private def verifyClosureRowLibArtifacts
    (closureReleaseDir oleanBaseSource : System.FilePath)
    (modName : String)
    (row : Lean.Json) : IO Bool := do
  let .ok artifacts := row.getObjVal? "artifacts" | return false
  let relBase := modName.replace "." "/"
  let relOlean := relBase ++ ".olean"
  let oleanPath := oleanBaseSource / relOlean
  if !(← oleanPath.pathExists) then
    return false
  let exactOleanKey := (closureReleaseDir / "lib" / relOlean).toString
  let some wantOleanSha ← findReceiptArtifactSha artifacts exactOleanKey oleanPath | return false
  let actualOleanSha ← Ffi.sha256File oleanPath.toString
  if !(ProofAudit.isSha256Hex wantOleanSha && actualOleanSha == wantOleanSha) then
    return false
  let companions : Array (String × System.FilePath) := #[
    (relBase ++ ".olean.private", System.FilePath.mk (oleanPath.toString ++ ".private")),
    (relBase ++ ".olean.server",  System.FilePath.mk (oleanPath.toString ++ ".server")),
    (relBase ++ ".ir",            oleanPath.withExtension "ir"),
    (relBase ++ ".ir.sig",        oleanPath.withExtension "ir.sig")
  ]
  for (relComp, compPath) in companions do
    let exactCompKey := (closureReleaseDir / "lib" / relComp).toString
    let recordedSha? ← findReceiptArtifactSha artifacts exactCompKey compPath
    let existsOnDisk ← compPath.pathExists
    match recordedSha?, existsOnDisk with
    | some wantSha, true =>
      let actualSha ← Ffi.sha256File compPath.toString
      if !(ProofAudit.isSha256Hex wantSha && actualSha == wantSha) then
        return false
    | some _, false =>
      return false
    | none, true =>
      -- Stray companion on disk not attested by closure receipt: fail closed.
      return false
    | none, false =>
      pure ()
  return true

/-- Verify which discovered SDK modules in `base` are provably supplied by the active runtime
    closure receipt (`closureReleaseDir/receipt.json`):
    1. `receipt.json` must have schema `lakeport.current-runtime-closure/1`, non-empty `modules`,
       and `roots` contained in `modules`.
    2. `oleanBaseSource` must canonically resolve to `closureReleaseDir / "lib"`, and
       `closureArchive` must be bound in `receipt["archives"]` with matching SHA-256.
    3. Each matched SDK module must be a `.lean` file in an SDK package whose canonical path
       either matches `row["source"]` or shares the exact `packages/...` relative path in the
       current repo worktree, whose `source_sha256` matches, and whose `.olean` and any
       split-module companions in `oleanBaseSource` match `row["artifacts"]` (with no stray
       unrecorded companions).
    4. Every transitive non-upstream import of a matched module in `receipt["modules"]` must have
       a valid `imports` array, exist in `receipt["modules"]` with `.olean` (+ companion) SHA-256
       matching `row["artifacts"]`, and if that import is also discovered in `modMap`, it must
       itself pass receipt verification (so editing any runtime-provided SDK module invalidates
       both itself and downstream SDK dependents). -/
def matchRuntimeClosureSdkModules
    (closureReleaseDir oleanBaseSource closureArchive repoDir : System.FilePath)
    (base : Array String)
    (packages : Array Package)
    (modMap : Std.HashMap String Module)
    (sortedNames : Array String) : IO (Array String) := do
  let receiptPath := closureReleaseDir / "receipt.json"
  let some parsedReceipt ← loadParsedClosureReceipt receiptPath | return #[]
  let rowMap := parsedReceipt.rowMap

  -- Verify `oleanBaseSource` is bound to `closureReleaseDir / "lib"`.
  let oleanBaseReal? ← try some <$> IO.FS.realPath oleanBaseSource catch _ => pure none
  let releaseLibReal? ← try some <$> IO.FS.realPath (closureReleaseDir / "lib") catch _ => pure none
  if oleanBaseReal?.isNone || oleanBaseReal? != releaseLibReal? then
    return #[]

  -- Verify `closureArchive` is bound in `receipt["archives"]` with matching SHA-256.
  if !(← closureArchive.pathExists) then
    return #[]
  let archiveBound ← match parsedReceipt.archivesJson with
    | some archivesJson =>
      match ← findReceiptArtifactSha archivesJson closureArchive.toString closureArchive with
      | some wantSha =>
        let actualSha ← Ffi.sha256File closureArchive.toString
        pure (ProofAudit.isSha256Hex wantSha && actualSha == wantSha)
      | none => pure false
    | none => pure false
  if !archiveBound then
    return #[]

  let repoReal? ← try some <$> IO.FS.realPath repoDir catch _ => pure none

  -- Pass 1: verify each candidate SDK module individually against source + .olean + companion receipt entries.
  let mut directMatched : Std.HashMap String Bool := {}
  let mut verifiedLibArtifacts : Std.HashMap String Bool := {}
  for name in sortedNames do
    if !base.contains name then
      continue
    let m := modMap.get! name
    let sdk := packages.any (fun p => p.isSdk && p.root == m.pkgRoot)
    if !(sdk && m.kind == "lean") then
      continue
    let some row := rowMap.get? name | continue
    let some recordedSource := (row.getObjValAs? String "source").toOption | continue
    let some recordedSha := (row.getObjValAs? String "source_sha256").toOption | continue
    let source ← IO.FS.realPath m.source
    let sourceSha ← Ffi.sha256File source.toString
    if sourceSha != recordedSha then
      continue
    let recordedReal? ← try some <$> IO.FS.realPath recordedSource catch _ => pure none
    let exactPath := recordedReal? == some source
    let sameWorktreeSdkPath :=
      match sdkPackagesRelPath? repoReal? source with
      | some rel => recordedSourceMatchesSdkRel recordedSource rel
      | none => false
    if !(exactPath || sameWorktreeSdkPath) then
      continue
    let okLib ← verifyClosureRowLibArtifacts closureReleaseDir oleanBaseSource name row
    verifiedLibArtifacts := verifiedLibArtifacts.insert name okLib
    if okLib then
      directMatched := directMatched.insert name true

  -- Pass 2: verify transitive dependency closure in `receipt["modules"]`, `modMap`, and lib artifact hashes.
  let mut suppliedByRuntime : Array String := #[]
  for name in sortedNames do
    if !(directMatched.getD name false) then
      continue
    let mut visited : Std.HashMap String Bool := ({} : Std.HashMap String Bool).insert name true
    let mut queue : Array String := #[name]
    let mut qIdx : Nat := 0
    let mut depsCoherent := true
    while qIdx < queue.size && depsCoherent do
      let cur := queue[qIdx]!
      qIdx := qIdx + 1
      match rowMap.get? cur with
      | none => depsCoherent := false
      | some row =>
        match row.getObjValAs? (Array String) "imports" with
        | .error _ =>
          -- Fail closed on missing or non-array `imports` field in receipt row.
          depsCoherent := false
        | .ok imps =>
          for dep in imps do
            if isUpstreamLeanModule dep then
              continue
            let some depRow := rowMap.get? dep
              | do depsCoherent := false; break
            if modMap.contains dep && !(directMatched.getD dep false) then
              depsCoherent := false
              break
            if !(visited.getD dep false) then
              let depOk ← match verifiedLibArtifacts.get? dep with
                | some ok => pure ok
                | none =>
                  let ok ← verifyClosureRowLibArtifacts closureReleaseDir oleanBaseSource dep depRow
                  verifiedLibArtifacts := verifiedLibArtifacts.insert dep ok
                  pure ok
              if !depOk then
                depsCoherent := false
                break
              visited := visited.insert dep true
              queue := queue.push dep
    if depsCoherent then
      suppliedByRuntime := suppliedByRuntime.push name
  return suppliedByRuntime

private def stepDiscover (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let mut st := st0
  let mut modMap : Std.HashMap String Module := {}
  let mut modNames : Array String := #[]
  for pkg in st.packages do
    match ← Project.discoverPackageModules pkg st.target with
    | .error e => return .error e
    | .ok pMods =>
      for m in pMods do
        if let some prev := modMap.get? m.name then
          let disp ← relDisplay m.source
          st := pushErr st disp 1 1 s!"module {m.name} is defined by both {prev.pkgName} and {pkg.name}"
        modMap := modMap.insert m.name m
        if !modNames.contains m.name then
          modNames := modNames.push m.name
  let sortedNames := Toolchain.sortByteOrder modNames
  let base ← Project.baseModules
  let suppliedByRuntime ← matchRuntimeClosureSdkModules
    Toolchain.closureReleaseDir
    Toolchain.oleanBaseSource
    Toolchain.closureArchive
    Toolchain.repoDir
    base st.packages modMap sortedNames
  for name in sortedNames do
    let m := modMap.get! name
    if base.contains name then
      if !suppliedByRuntime.contains name then
        let disp ← relDisplay m.source
        st := pushErr st disp 1 1 s!"module {name} shadows a module of the Lakeport runtime closure (only exact SDK sources bound to the active closure receipt, archive, .olean, and dependencies may use the base)"
    if name == rootModuleName then
      let disp ← relDisplay m.source
      st := pushErr st disp 1 1 s!"{rootModuleName} is reserved for the generated root module"
  for name in suppliedByRuntime do
    modMap := modMap.erase name
  st := { st with base, modules := modMap, moduleNames := sortedNames.filter (fun name => !suppliedByRuntime.contains name) }
  match failIfErrors st "discover" with
  | .error e => return .error e
  | .ok () => return .ok st

private def stepLoadGlobals (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let t0 ← Ffi.nowMs
  Progress.phaseStart "css:load"
  let mut st := st0
  let mut sheets : Array Sheet := #[]
  let mut allCssText : String := ""
  let mut orderPkgs : Array Package := #[st.app]
  for p in st.packages do
    if p.root.toString != st.app.root.toString && !p.isSdk then
      orderPkgs := orderPkgs.push p

  let nonSdkSrcDirs : Array System.FilePath :=
    (st.packages.filter (!·.isSdk)).map (·.srcDir)

  let twDet ← Tailwind.detectTailwind st.config st.app.lakeport.css
  let mut twActive := twDet.enabled
  let mut twMeta : Option Lean.Json := none
  let mut cssDeps : Array System.FilePath := #[]

  for pkg in orderPkgs do
    let isApp := pkg.root.toString == st.app.root.toString
    -- Resolve package global CSS path (for app: lakeport.json css.entry -> lakefile.toml css -> auto-detected Tailwind entry)
    let cssSpec : Option (Option System.FilePath × String × Bool) ← do
      if isApp then
        if let some cfgEntry := st.config.css.entry then
          if !cfgEntry.isEmpty then
            let p := pkg.root / cfgEntry
            if !(← p.pathExists) then
              let cfgDisp ← relDisplay (pkg.root / "lakeport.json")
              st := pushErr st cfgDisp 1 1 s!"css.entry = \"{cfgEntry}\" not found"
              pure none
            else
              pure (some (some p, ← IO.FS.readFile p, false))
          else pure none
        else if let some cssRel := pkg.lakeport.css then
          if !cssRel.isEmpty then
            let p := pkg.root / cssRel
            if !(← p.pathExists) then
              let lfDisp ← relDisplay (pkg.root / "lakefile.toml")
              st := pushErr st lfDisp 1 1 s!"[lakeport] css = \"{cssRel}\" not found"
              pure none
            else
              pure (some (some p, ← IO.FS.readFile p, false))
          else if twDet.enabled then
            match twDet.entryPath with
            | some ep => pure (some (some ep, ← IO.FS.readFile ep, false))
            | none =>
              if twDet.synthesized then
                pure (some (none, "@import \"tailwindcss\";\n", true))
              else pure none
          else pure none
        else if twDet.enabled then
          match twDet.entryPath with
          | some ep => pure (some (some ep, ← IO.FS.readFile ep, false))
          | none =>
            if twDet.synthesized then
              pure (some (none, "@import \"tailwindcss\";\n", true))
            else pure none
        else
          pure none
      else
        if let some cssRel := pkg.lakeport.css then
          if !cssRel.isEmpty then
            let p := pkg.root / cssRel
            if !(← p.pathExists) then
              let lfDisp ← relDisplay (pkg.root / "lakefile.toml")
              st := pushErr st lfDisp 1 1 s!"[lakeport] css = \"{cssRel}\" not found"
              pure none
            else
              pure (some (some p, ← IO.FS.readFile p, false))
          else pure none
        else pure none

    if let some (pathOpt, raw, isSynth) := cssSpec then
      let disp ← match pathOpt with
        | some p => relDisplay p
        | none => pure "<lakeport tailwind>"
      let isTw := isSynth || Tailwind.cssUsesTailwind raw || (isApp && st.config.css.tailwind.enabled == some true)
      let transformInp : PluginHooks.CssTransformInput := {
        code := raw
        id := disp
        kind := if isTw then "tailwind" else "global"
        target := st.target
        isRelease := st.release
        sourcePath := pathOpt
        srcDirs := if isApp then nonSdkSrcDirs else #[pkg.srcDir]
        buildDir := st.buildDir
      }
      match ← st.pipeline.runCssTransform transformInp with
      | .error (.buildFailed ds _) =>
        st := { st with diags := st.diags ++ ds }
      | .error e =>
        st := pushErr st disp 1 1 e.toString "css-transform"
      | .ok tr =>
        cssDeps := cssDeps ++ tr.dependencies
        if let some gen := tr.generatedBy then
          if gen.startsWith "tailwindcss" then
            twActive := true
        if let some metaVal := tr.metadata then
          twMeta := some metaVal
          twActive := true
        allCssText := allCssText ++ "\n" ++ tr.code
        match CssParser.parseGlobal tr.code disp pkg.name with
        | .ok sh => sheets := sheets.push sh
        | .error (.cssError ep el ec em) => st := pushErr st ep el ec em "css-parse"
        | .error e => st := pushErr st disp 1 1 e.toString "css-parse"

  -- Discover project custom fonts and synthesize `@font-face` rules for any not already declared in CSS
  let projectFonts ← Assets.discoverProjectFonts st.app.root st.config.assets
  if !projectFonts.isEmpty then
    let fontCss := Assets.generateFontFaceCss projectFonts allCssText
    if !(strTrim fontCss).isEmpty then
      match CssParser.parseGlobal fontCss "<lakeport fonts>" st.app.name with
      | .ok fsh => sheets := sheets.push fsh
      | .error (.cssError ep el ec em) => st := pushErr st ep el ec em "css-parse"
      | .error e => st := pushErr st "<lakeport fonts>" 1 1 e.toString "css-parse"

  let gSet := (CssParser.globalClasses sheets).map (·.1)
  let theme := CssParser.themeColors sheets
  let t1 ← Ffi.nowMs
  let detail :=
    if twActive then s!"{sheets.size} sheet(s), tailwind v4 active, {gSet.size} classes"
    else s!"{sheets.size} sheet(s), {gSet.size} classes"
  st.pipeline.recordPhase "css:load" (t1 - t0).toNat detail
  st := { st with
    globalSheets := sheets
    globalSet := gSet
    themeColors := theme
    tailwindActive := twActive
    tailwindMeta := twMeta
    cssDependencies := cssDeps
    discoveredFonts := projectFonts
  }
  match failIfErrors st "css" with
  | .error e => return .error e
  | .ok () => return .ok st

private def stepLower (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let t0 ← Ffi.nowMs
  Progress.phaseStart "lower"
  let mut st := st0
  IO.FS.createDirAll st.genDir
  let cacheRef ← IO.mkRef st.cssCache
  let localsRef ← IO.mkRef st.localSheets
  let extraDiagsRef ← IO.mkRef (#[] : Array Diag)

  let globalCheck : String → Bool := fun tok =>
    st.globalSet.contains tok ||
    (Utilities.resolve tok st.themeColors).isSome ||
    (st.tailwindActive && Tailwind.isTailwindMarkerClass tok)

  for name in st.moduleNames do
    let m := st.modules.get! name
    if m.kind != "lp" then
      continue
    let rawText ← IO.FS.readFile m.source
    let text ← match ← st.pipeline.runTransform rawText m.source.toString with
      | .ok tr => pure tr.code
      | .error (.buildFailed ds _) =>
        st := { st with diags := st.diags ++ ds }
        pure rawText
      | .error e =>
        let disp ← relDisplay m.source
        st := pushErr st disp 1 1 e.toString "transform"
        pure rawText
    let srcDisp ← relDisplay m.source
    let realLpDir ← match m.source.parent with
      | some par => try IO.FS.realPath par catch _ => pure par
      | none => IO.currentDir

    let cssLoader : System.FilePath → String → IO (Except CliError Sheet) := fun candPath _bindName => do
      -- Resolve relative to the actual `.lp` directory if `candPath` was constructed against `srcDisp`
      let resolvedCand ←
        if ← candPath.pathExists then
          IO.FS.realPath candPath
        else
          let baseName := candPath.fileName.getD candPath.toString
          let alt := realLpDir / baseName
          if ← alt.pathExists then IO.FS.realPath alt else pure candPath
      if !(← resolvedCand.pathExists) then
        return .error (.lpError s!"stylesheet {candPath} not found")
      let key := resolvedCand.toString
      let cache ← cacheRef.get
      if let some cachedOpt := cache.get? key then
        match cachedOpt with
        | some sh => return .ok sh
        | none => return .error (.lpError s!"stylesheet {candPath} failed to parse")
      match findPackageOf st.packages resolvedCand with
      | none =>
        return .error (.lpError s!"stylesheet {candPath} is outside every package srcDir")
      | some (pkgIdx, pkg, relPosix) =>
        let disp ← relDisplay resolvedCand
        let cssRaw ← IO.FS.readFile resolvedCand
        let cssTransformed ← match ← st.pipeline.runCssTransform {
          code := cssRaw
          id := disp
          kind := "local"
          target := st.target
          isRelease := st.release
          sourcePath := some resolvedCand
          srcDirs := #[pkg.srcDir]
          buildDir := st.buildDir
        } with
          | .ok tr => pure tr.code
          | .error (.buildFailed ds _) =>
            extraDiagsRef.modify fun acc => acc ++ ds
            pure cssRaw
          | .error e =>
            extraDiagsRef.modify fun acc => acc.push { file := disp, line := 1, col := 1, message := e.toString, code := "css-transform" }
            pure cssRaw
        match CssParser.parseLocal cssTransformed disp relPosix "" pkg.name (pkgIdx, relPosix) with
        | .ok sh =>
          cacheRef.modify fun c => c.insert key (some sh)
          localsRef.modify fun arr => arr.push sh
          return .ok sh
        | .error (.cssError ep el ec em) =>
          cacheRef.modify fun c => c.insert key none
          extraDiagsRef.modify fun ds => ds.push { file := ep, line := el, col := ec, message := em, code := "css-parse" }
          -- Return dummy empty sheet so `LpTsx.lower` doesn't duplicate the css-parse error
          return .ok { path := disp, kind := "local", nodes := #[], packageName := pkg.name, orderKey := (pkgIdx, relPosix) }
        | .error e =>
          cacheRef.modify fun c => c.insert key none
          return .error e

    let res ← LpTsx.lower text (System.FilePath.mk srcDisp) cssLoader none st.precheck (some globalCheck) name
    let extraCssDiags ← extraDiagsRef.get
    extraDiagsRef.set #[]
    st := { st with
      lpResults := st.lpResults.insert name res
      diags := st.diags ++ extraCssDiags ++ res.diagnostics
    }
    let outLean := st.genDir / (m.rel ++ ".lean")
    if let some par := outLean.parent then
      IO.FS.createDirAll par
    let shouldWrite ←
      if ← outLean.pathExists then
        let prev ← IO.FS.readFile outLean
        pure (prev != res.lean)
      else
        pure true
    if shouldWrite then
      IO.FS.writeFile outLean res.lean
    let outDisp ← relDisplay outLean
    LpTsx.writeMap (st.genDir / (m.rel ++ ".lean.map.json")) res.segments srcDisp outDisp name

  let t1 ← Ffi.nowMs
  st.pipeline.recordPhase "lower" (t1 - t0).toNat s!"{st.lpResults.size} .lp module(s)"
  st := { st with cssCache := (← cacheRef.get), localSheets := (← localsRef.get) }
  match failIfErrors st "lower" with
  | .error e => return .error e
  | .ok () => return .ok st

private def stepBundle (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let t0 ← Ffi.nowMs
  Progress.phaseStart "css:bundle"
  let mut st := st0
  let mut usedList : Array (String × (String × Nat × Nat)) := #[]
  for name in st.moduleNames do
    if let some r := st.lpResults.get? name then
      for (tok, l, c) in r.globalClasses do
        if !usedList.any (fun (k, _) => k == tok) then
          usedList := usedList.push (tok, (name, l, c))
  let utilTokens := (usedList.map (·.1)).filter (fun t => !st.globalSet.contains t)
  let (utilCss, generatedUtils) := Utilities.css utilTokens st.themeColors
  let utilSheet ← match CssParser.parseGlobal utilCss "<lakeport utilities>" "" (0, "") "utilities" with
    | .ok sh => pure sh
    | .error e => return .error e

  let sortedLocals := st.localSheets.qsort fun a b =>
    if a.orderKey.1 != b.orderKey.1 then a.orderKey.1 < b.orderKey.1
    else Toolchain.byteLt a.orderKey.2 b.orderKey.2
  let depLocals := sortedLocals.filter (fun s => s.packageName != st.app.name)
  let appLocals := sortedLocals.filter (fun s => s.packageName == st.app.name)
  let sheets := st.globalSheets ++ depLocals ++ appLocals ++ #[utilSheet]
  let banner := s!"bundle.css for {st.app.name}, generated by lakeport (lp_css) — do not edit"
  let bundleText := CssParser.bundleCss sheets banner
  let flat := CssParser.flattenAll sheets

  let blob ← match LpCss.encode flat.rules flat.keyframes flat.registrations flat.fontFaces flat.counterStyles flat.positionTries flat.fontFeatureValues flat.fontPaletteValues flat.viewTransitionRules with
    | .ok b => pure b
    | .error e => return .error e
  let ver ← match LpCss.verify blob flat.rules flat.keyframes flat.registrations flat.fontFaces flat.counterStyles flat.positionTries flat.fontFeatureValues flat.fontPaletteValues flat.viewTransitionRules with
    | .ok d => pure d
    | .error e => return .error e

  let outDir := st.buildDir / "css"
  IO.FS.createDirAll outDir
  IO.FS.writeFile (outDir / "bundle.css") bundleText
  IO.FS.writeBinFile (outDir / "bundle.lpcss") blob
  IO.FS.writeFile (outDir / "utilities.css") utilCss

  let bCssSha := Ffi.sha256Str bundleText
  let bLpcssSha := Ffi.sha256Bytes blob

  let layerPairs := (List.range flat.layers.size).map fun (idx : Nat) => (flat.layers[idx]!, jsonNat idx)
  let verJson := Lean.Json.mkObj [
    ("round_trip", .bool true),
    ("version", .num ver.version),
    ("rules", .num ver.rules.size),
    ("keyframes", .num ver.keyframes.size),
    ("strings", .num ver.strings.size),
    ("bytes", .num blob.size)
  ]
  let sheetsJson := sheets.map fun s =>
    Lean.Json.mkObj [
      ("path", .str s.path),
      ("kind", .str s.kind),
      ("canonical", .str s.canonical),
      ("package", .str s.packageName),
      ("exports", Lean.Json.mkObj (s.exports.toList.map fun (k, v) => (k, Lean.Json.str v)))
    ]
  let cssRep := Lean.Json.mkObj [
    ("sheets", .arr sheetsJson),
    ("layer_order", Lean.Json.mkObj layerPairs),
    ("unlayered_layer_order", .num CssParser.unlayered.toNat),
    ("global_classes", .arr ((Toolchain.sortByteOrder st.globalSet).map Lean.Json.str)),
    ("theme_colors", .arr (st.themeColors.map Lean.Json.str)),
    ("utilities_used", .arr (generatedUtils.map Lean.Json.str)),
    ("tailwind_active", .bool st.tailwindActive),
    ("tailwind", st.tailwindMeta.getD .null),
    ("native_rules", .num flat.rules.size),
    ("native_keyframes", .num flat.keyframes.size),
    ("native_skipped", .arr (flat.skipped.map SkippedItem.toJson)),
    ("lpcss_verify", verJson),
    ("bundle_css_sha256", .str bCssSha),
    ("bundle_lpcss_sha256", .str bLpcssSha)
  ]
  Toolchain.saveJson (outDir / "css-report.json") cssRep
  let cssPhase := Lean.Json.mkObj [
    ("tailwind_active", .bool st.tailwindActive),
    ("native_rules", .num flat.rules.size),
    ("native_keyframes", .num flat.keyframes.size),
    ("native_skipped_count", .num flat.skipped.size),
    ("lpcss_verify", verJson),
    ("bundle_css_sha256", .str bCssSha),
    ("bundle_lpcss_sha256", .str bLpcssSha),
    ("utilities_used", .arr (generatedUtils.map Lean.Json.str))
  ]
  let t1 ← Ffi.nowMs
  st.pipeline.recordPhase "css:bundle" (t1 - t0).toNat s!"{flat.rules.size} native rules, {blob.size} B lpcss"
  st := setPhase { st with
    cssOutDir := outDir
    bundleCssSha256 := bCssSha
    bundleLpcssSha256 := bLpcssSha
    nativeRulesCount := flat.rules.size
    nativeKeyframesCount := flat.keyframes.size
    nativeSkippedCount := flat.skipped.size
    cssReportJson := cssRep
  } "css" cssPhase
  if let some twMetaVal := st.tailwindMeta then
    st := setPhase st "tailwind" twMetaVal
  return .ok st

private def stepRootModule (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let mut st := st0
  let lk := st.app.lakeport
  match lk.entry with
  | none =>
    if !st.requireEntry then
      return .ok { st with rootMod := none }
    else
      let lfDisp ← relDisplay (st.app.root / "lakefile.toml")
      st := pushErr st lfDisp 1 1 "[lakeport] entry = \"<Module>\" is required"
      return .error (.buildFailed st.diags "root")
  | some entry =>
    if !st.modules.contains entry then
      let lfDisp ← relDisplay (st.app.root / "lakefile.toml")
      st := pushErr st lfDisp 1 1 s!"[lakeport] entry module {entry} not found"
      return .error (.buildFailed st.diags "root")
    let appDecl := lk.app.getD (entry ++ ".app")
    let ep0 := lk.hostEpoch[0]?.getD 42
    let ep1 := lk.hostEpoch[1]?.getD 1
    let ep2 := lk.hostEpoch[2]?.getD 1
    let cap := lk.nodeCapacity
    let hmrLines : Array String := match lk.hmrSave, lk.hmrLoad, lk.hmrLaw with
      | some save, some load, some law => #[
        s!"example (d) : {load} ({save} d) = some d := {law} d",
        "@[export lakeport_checkpoint]",
        "def checkpoint (ctx : LakeportStyle.StyledApp.Context app) : ByteArray :=",
        s!"  match ctx.2 with | .pending p => {save} p.genesis | .ready r => {save} r.machine.domain",
        "@[export lakeport_restore]",
        "def restore (bytes : ByteArray) (reload : UInt32) : Option (LakeportStyle.StyledApp.Context app) := do",
        s!"  let d ← {load} bytes",
        "  pure ⟨LakeportStyle.StyledApp.spec app, .pending ⟨{ app.hostEpoch with reload := reload.toNat }, app.nodeCapacity, d⟩⟩"
      ]
      | _, _, _ => #[
        "@[export lakeport_checkpoint]",
        "def checkpoint (_ : LakeportStyle.StyledApp.Context app) : ByteArray := ByteArray.empty",
        "@[export lakeport_restore]",
        "def restore (_ : ByteArray) (_ : UInt32) : Option (LakeportStyle.StyledApp.Context app) := none"
      ]
    let lines : Array String := #[
      s!"import {entry}",
      "import LakeportStyle",
      s!"/-! Generated application root for package `{st.app.name}`. Exports `lakeport_create` and",
      s!"`lakeport_step` for the instance runtime (glue ABI 5) and styled app `{appDecl}`. -/",
      s!"namespace {rootModuleName}",
      "",
      "/-- The application with the host epoch and node capacity of `[lakeport]`. -/",
      s!"def app := \{ {appDecl} with hostEpoch := ⟨{ep0}, {ep1}, {ep2}⟩, nodeCapacity := {cap} }",
      "",
      "@[export lakeport_create]",
      "def create (u : Unit) := LakeportStyle.StyledApp.create app u",
      "",
      "@[export lakeport_step]",
      "def step (ctx : LakeportStyle.StyledApp.Context app) (req : ByteArray) (publicCap heldCap : UInt32) :=",
      "  LakeportStyle.StyledApp.step ctx req publicCap heldCap",
      "",
      ""
    ] ++ hmrLines ++ #[s!"end {rootModuleName}", ""]
    let text := "\n".intercalate lines.toList
    let path := st.genDir / (rootModuleName ++ ".lean")
    IO.FS.createDirAll st.genDir
    let shouldWrite ←
      if ← path.pathExists then
        pure ((← IO.FS.readFile path) != text)
      else
        pure true
    if shouldWrite then
      IO.FS.writeFile path text
    let rMod : Module := {
      name := rootModuleName
      pkgName := st.app.name
      pkgRoot := st.app.root
      pkgSrcDir := st.app.srcDir
      kind := "root"
      source := path
      baseSource := path
    }
    return .ok { st with rootMod := some rMod }

private def moduleSourceLoc (st : PipelineState) (m : Module) : System.FilePath × String :=
  if m.kind == "lean" then
    (m.pkgSrcDir, m.rel ++ ".lean")
  else
    (st.genDir, m.rel ++ ".lean")

/-- Parsed Lean 4.35 module header metadata extracted via official `Lean.Parser.parseHeader`. -/
structure LeanHeaderInfo where
  isModule : Bool := false
  imports  : Array (String × Nat × Nat) := #[]
  deriving Repr, Inhabited, BEq

/-- Parse a Lean 4.35 module header via the official pinned `Lean.Parser.parseHeader`,
    returning whether the file declares a split `module` and all `(moduleName, line1, col1)`
    imports. Handles `module`, `prelude`, `[public] [meta] import [all] <Mod>`, arbitrary
    whitespace, newlines, line comments, nested block comments between keywords and module
    names, consecutive imports on one line, guillemet/Unicode identifiers, and exact
    header/body boundaries (module docs, doc comments, `public def`, `meta def`, etc.)
    without lexical approximation. -/
def parseLeanHeaderInfo (src : String) (fileName : String := "<input>") : IO LeanHeaderInfo := do
  let inputCtx := Lean.Parser.mkInputContext src fileName
  let (header, _, _) ← Lean.Parser.parseHeader inputCtx
  let mut isMod := false
  let mut out : Array (String × Nat × Nat) := #[]
  if let `(Lean.Parser.Module.header| $[module%$modTk?]? $[prelude]? $importsStx*) := header then
    isMod := modTk?.isSome
    for impStx in importsStx do
      if let `(Lean.Parser.Module.import| $[public]? $[meta]? import $[all]? $mod) := impStx then
        let id := mod.getId
        if !id.isAnonymous then
          let pos := inputCtx.fileMap.toPosition (mod.raw.getPos?.getD 0)
          out := out.push (id.toStringWithSep "." false, pos.line, pos.column + 1)
  return { isModule := isMod, imports := out }

/-- Scan a Lean 4.35 module header for `(moduleName, line1, col1)` imports via the official
    pinned `Lean.Parser.parseHeader`. -/
def scanLeanHeaderImports (src : String) (fileName : String := "<input>") :
    IO (Array (String × Nat × Nat)) :=
  return (← parseLeanHeaderInfo src fileName).imports

private partial def stepGraph (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let mut st := st0
  let mut allm := st.modules
  let mut allNames := st.moduleNames
  if let some rm := st.rootMod then
    allm := allm.insert rootModuleName rm
    allNames := Toolchain.sortByteOrder (allNames.push rootModuleName)

  let mut depsMap : Std.HashMap String (Array String) := {}
  let mut importErrors : Std.HashMap String (Array Diag) := {}
  for name in allNames do
    let m := allm.get! name
    let (root, rel) := moduleSourceLoc st m
    let imps ←
      if m.kind == "lp" then
        let lpRes := st.lpResults.get! m.name
        pure (lpRes.imports.push ("LakeportStyle", 1, 1))
      else
        let srcPath := root / rel
        let text ← IO.FS.readFile srcPath
        scanLeanHeaderImports text srcPath.toString
    let mut ds : Array String := #[]
    for (imp, l, c) in imps do
      if allm.contains imp then
        if !ds.contains imp then
          ds := ds.push imp
      else if !st.base.contains imp then
        let disp ← relDisplay m.source
        importErrors := importErrors.insert name ((importErrors.getD name #[]).push {
          file := disp, line := l, col := c, code := "import",
          message := s!"unknown module {imp} (not in this project, its [[require]] packages, the Lakeport SDK or the runtime closure)" })
    depsMap := depsMap.insert name (Toolchain.sortByteOrder ds)

  let stateRef ← IO.mkRef ({} : Std.HashMap String Nat)
  let orderRef ← IO.mkRef (#[] : Array String)
  let errRef ← IO.mkRef (#[] : Array Diag)

  let rec visit (n : String) (stack : Array String) : IO Unit := do
    let vState := (← stateRef.get).getD n 0
    if vState == 2 then return ()
    if vState == 1 then
      let m := allm.get! n
      let disp ← relDisplay m.source
      let cyc := " -> ".intercalate (stack.push n).toList
      errRef.modify fun arr => arr.push { file := disp, line := 1, col := 1, message := s!"import cycle: {cyc}", code := "import" }
      return ()
    stateRef.modify fun s => s.insert n 1
    errRef.modify (· ++ importErrors.getD n #[])
    for d in depsMap.getD n #[] do
      visit d (stack.push n)
    stateRef.modify fun s => s.insert n 2
    orderRef.modify fun o => o.push n

  for n in allNames do
    let m := allm.get! n
    -- Check every application/dependency source, but compile SDK sources only
    -- when imported. Retired or optional SDK ports are not application roots.
    if n == rootModuleName || !(st.packages.any (fun p => p.isSdk && p.root == m.pkgRoot)) then
      visit n #[]

  let cycErrs ← errRef.get
  st := { st with
    diags := st.diags ++ cycErrs
    allModules := allm
    deps := depsMap
    order := (← orderRef.get)
  }
  match failIfErrors st "imports" with
  | .error e => return .error e
  | .ok () => return .ok st

def computeClosure (st : PipelineState) (startName : String) : Array String := Id.run do
  let mut visited : Std.HashMap String Bool := {}
  let mut todo : Array String := #[startName]
  while !todo.isEmpty do
    let n := todo.back!
    todo := todo.pop
    if visited.contains n then
      continue
    visited := visited.insert n true
    for d in st.deps.getD n #[] do
      todo := todo.push d
  return st.order.filter (fun n => visited.contains n)

private def mapLeanDiag (st : PipelineState) (m : Module) (msg : Lean.Json) : IO (Option Diag) := do
  let sev := (msg.getObjValAs? String "severity").toOption.getD "info"
  if sev != "error" && sev != "warning" then
    return none
  let posObj ← match msg.getObjVal? "pos" with
    | .ok p => pure p
    | .error _ => return none
  let line := (posObj.getObjValAs? Nat "line").toOption.getD 1
  let col0 := (posObj.getObjValAs? Nat "column").toOption.getD 0
  let data := (msg.getObjValAs? String "data").toOption.getD ""
  let fileDisp ← relDisplay m.source
  let (sl, sc, bindings) :=
    if m.kind == "lp" then
      match st.lpResults.get? m.name with
      | some lpRes =>
        let (ml, mc) := LpTsx.mapPosition0 lpRes.segments line col0
        (ml, mc, lpRes.css)
      | none => (line, col0 + 1, #[])
    else
      (line, col0 + 1, #[])
  let inlineHint := LpTsx.diagHint data bindings
  let hintOpt := LpTsx.diagHintText? data bindings
  let lines := data.splitOn "\n"
  let first := lines[0]?.getD ""
  let rest := strDrop data first.length
  let formatted := first ++ inlineHint ++ (rest.replace "\n" "\n    ")
  return some {
    file := fileDisp
    line := sl
    col := sc
    message := formatted
    code := "lean"
    severity := if sev == "error" then "error" else sev
    hint := hintOpt
  }

private def countInitLeanOrLakeCalls (ctext : String) : Nat := Id.run do
  let mut hits := 0
  for pfx in #["initialize_Lean_", "initialize_Lean(", "initialize_Lake_", "initialize_Lake("] do
    hits := hits + countSubstrStr ctext pfx
  return hits

private def stripLeanComments (s : String) : String := Id.run do
  let chars := s.toList.toArray
  let n := chars.size
  let mut out : Array Char := Array.mkEmpty n
  let mut i : Nat := 0
  let mut blockDepth : Nat := 0
  let mut inLineComment : Bool := false
  let mut inString : Bool := false
  while i < n do
    let c := chars[i]!
    let next : Char := if i + 1 < n then chars[i + 1]! else '\x00'
    if inLineComment then
      if c == '\n' then
        inLineComment := false
        out := out.push '\n'
      i := i + 1
    else if blockDepth > 0 then
      if c == '/' && next == '-' then
        blockDepth := blockDepth + 1
        i := i + 2
      else if c == '-' && next == '/' then
        blockDepth := blockDepth - 1
        i := i + 2
      else
        if c == '\n' then out := out.push '\n'
        i := i + 1
    else if inString then
      out := out.push ' '
      if c == '\\' && i + 1 < n then
        i := i + 2
      else
        if c == '"' then inString := false
        i := i + 1
    else
      if c == '"' then
        inString := true
        out := out.push ' '
        i := i + 1
      else if c == '-' && next == '-' then
        inLineComment := true
        i := i + 2
      else if c == '/' && next == '-' then
        blockDepth := 1
        i := i + 2
      else
        out := out.push c
        i := i + 1
  return String.ofList out.toList

private def hasDeclKeyword (cleanText : String) (kw : String) : Bool := Id.run do
  for line in cleanText.splitOn "\n" do
    let t := strTrimStart line
    for pfx in #["", "private ", "protected ", "noncomputable ", "partial ", "unsafe ", "@[simp] "] do
      let pat := pfx ++ kw
      if t.startsWith pat then
        return true
  return false

/-- True iff `raw` is a pure theorem/lemma Lean source with zero computational declarations. -/
private def isProofOnlyLeanText (raw : String) : Bool := Id.run do
  let clean := stripLeanComments raw
  let hasTheorem := hasDeclKeyword clean "theorem " || hasDeclKeyword clean "lemma "
  if !hasTheorem then return false
  for bad in #["def ", "abbrev ", "structure ", "inductive ", "class ", "instance ", "opaque ", "axiom ", "extern ", "macro ", "elab ", "syntax "] do
    if hasDeclKeyword clean bad then return false
  if countSubstrStr clean "@[export" > 0 || countSubstrStr clean "@[extern" > 0 then
    return false
  return true

/-- Resolve the bounded Lean compiler worker concurrency using the shared proved pure
    function `LeanScheduler.resolveScopedWorkerBudget` (`LAKEPORT_LEAN_JOBS` >
    `LAKEPORT_JOBS` > default bounded policy). Fails with a clear diagnostic naming the
    offending knob before any mutation or subprocess launch. -/
private def resolveLeanWorkerBudget :
    IO (Except CliError (LeanScheduler.WorkerBudgetDecision × Option Nat)) := do
  match ← WasmCache.resolveLeanWorkerBudgetEnv with
  | .ok res => return .ok res
  | .error msg => return .error (.toolError msg)

/-- Plan and validate dependency waves via `LeanScheduler.scheduleValidatedWaves`.
    Guarded by the kernel-proved validator before any artifact mutation or subprocess launch. -/
private def planAndValidateLeanWaves (st : PipelineState) :
    Except CliError (Array (Array String)) :=
  match LeanScheduler.scheduleValidatedWaves
      st.order
      (fun name => st.deps.getD name #[])
      st.base
      (fun name => st.allModules.contains name) with
  | .ok waves => .ok waves
  | .error err => .error (.toolError err.toMessage)

private def leanCompanions (olean : System.FilePath) (splitModule : Bool) : Array System.FilePath :=
  if !splitModule then #[] else
  #[System.FilePath.mk (olean.toString ++ ".private"),
    System.FilePath.mk (olean.toString ++ ".server"),
    olean.withExtension "ir", olean.withExtension "ir.sig"]

private def completeLeanModule (olean : System.FilePath) (splitModule : Bool) : IO Bool := do
  for f in #[olean] ++ leanCompanions olean splitModule do
    if !(← f.pathExists) then return false
  return true

/-- Generated module directories are inventories of this graph, not an additional
    import source. In particular an SDK module newly supplied by the selected
    runtime must not remain here and shadow its verified base artifact. -/
private def pruneModuleArtifacts (st : PipelineState) (stampsDir : System.FilePath)
    (baseFiles : Array String) : IO (Array String) := do
  let mut oleans : Array String := baseFiles
  let mut sources : Array String := #[]
  let mut stamps : Array String := #[]
  for name in st.order do
    if let some m := st.allModules.get? name then
      let (root, rel) := moduleSourceLoc st m
      let srcPath := root / rel
      let source ← IO.FS.readFile srcPath
      let split := (← parseLeanHeaderInfo source srcPath.toString).isModule
      let olean := System.FilePath.mk (m.rel ++ ".olean")
      oleans := oleans ++ ((#[olean, System.FilePath.mk (m.rel ++ ".ilean")] ++ leanCompanions olean split).map (·.toString))
      sources := sources.push (name ++ ".c")
      stamps := stamps.push (name ++ ".json")
  let mut removed : Array String := #[]
  for (dir, allowed) in #[(st.oleanDir, oleans), (st.cDir, sources), (stampsDir, stamps)] do
    for rel in (← listFilesRelSorted dir) do
      if !allowed.contains rel then
        IO.FS.removeFile (dir / rel)
        removed := removed.push ((dir / rel).toString)
  return removed

private def sharedLeanCacheDir : System.FilePath :=
  Toolchain.cacheHome / "lakeport/shared/olean-c-cache-v1"

/-- Canonical toolchain-relative pin name so shared/prebuilt SDK caches are portable across
    consumer installation prefixes while remaining bound to exact toolchain binary SHA-256s. -/
private def portablePinKey (fullPath : String) : String :=
  let norm := Toolchain.normSlashes fullPath
  if norm.endsWith "/bin/lean" then "bin/lean"
  else if norm.endsWith "/bin/lean.exe" then "bin/lean.exe"
  else if norm.endsWith "/lib/lean/libleanshared.so" then "lib/lean/libleanshared.so"
  else if norm.endsWith "/lib/lean/libleanshared_1.so" then "lib/lean/libleanshared_1.so"
  else if norm.endsWith "/lib/lean/libleanshared_2.so" then "lib/lean/libleanshared_2.so"
  else if norm.endsWith "/lib/lean/libInit_shared.so" then "lib/lean/libInit_shared.so"
  else (System.FilePath.mk fullPath).fileName.getD fullPath

/-- Read-only prebuilt SDK olean cache directories (explicit env override + consumer runtime bundle). -/
private def prebuiltSdkCacheDirs : IO (Array System.FilePath) := do
  let mut dirs : Array System.FilePath := #[]
  if let some raw ← IO.getEnv "LAKEPORT_PREBUILT_SDK_CACHE_DIR" then
    let trimmed := strTrim raw
    if !trimmed.isEmpty then
      let p := System.FilePath.mk trimmed
      Toolchain.assertNotDevShm "LAKEPORT_PREBUILT_SDK_CACHE_DIR" p
      if ← p.pathExists then
        dirs := dirs.push p
  if let some rtDir := Toolchain.closureReleaseDir.parent then
    let bundled := rtDir / "sdk-cache/olean-c-cache-v1"
    if (← bundled.pathExists) && !dirs.any (fun d => d.toString == bundled.toString) then
      dirs := dirs.push bundled
  return dirs

private def cleanModuleOutputs (sp olean ilean cfile : System.FilePath) : IO Unit := do
  if ← sp.pathExists then try IO.FS.removeFile sp catch _ => pure ()
  for f in #[olean, ilean, cfile] ++ leanCompanions olean true do
    if ← f.pathExists then try IO.FS.removeFile f catch _ => pure ()

/-- Content-addressed transitive artifact identity for a compiled module: hashes the module's
    compiled `.olean` + split-module companions + direct dependencies' artifact identities.
    Unlike source-hash propagation, comment/whitespace edits that produce byte-identical `.olean`
    artifacts do not cascade to reverse dependents, while any real interface, implementation,
    or transitive IR/borrow change propagates deterministically through the DAG. -/
private def mkArtifactBuildKey (dg : ProofAudit.ModuleArtifactDigests)
    (depArtPairs : Array (String × Lean.Json)) : String :=
  let payload := Lean.Json.mkObj [
    ("olean_sha256", .str dg.oleanSha256),
    ("split_module", .bool dg.splitModule),
    ("companions_sha256", dg.companionsJson),
    ("dep_artifacts", Lean.Json.mkObj depArtPairs.toList)
  ]
  Ffi.sha256Str payload.compress

private def computeSharedCacheKey (allowedAxJson : Lean.Json) (baseHash srcSha : String)
    (depPairs depArtPairs : Array (String × Lean.Json)) (portablePinsJson : Lean.Json)
    (rel : String) (proofOnly emitC : Bool) : String :=
  let sharedKeyPayload := Lean.Json.mkObj [
    ("schema", .str "lakeport-lean-cache/6"),
    ("proof_admission_policy", .str ProofAudit.admissionPolicyId),
    ("trust_boundary", .str ProofAudit.admissionTrustBoundary),
    ("allowed_axioms", allowedAxJson),
    ("import_mode", .str ProofAudit.admissionImportMode),
    ("runtime_base_sha256", .str baseHash),
    ("source_sha256", .str srcSha),
    ("deps", Lean.Json.mkObj depPairs.toList),
    ("dependency_build_keys", Lean.Json.mkObj depArtPairs.toList),
    ("pins", portablePinsJson),
    ("rel", .str rel),
    ("proof_only", .bool proofOnly),
    ("emit_c", .bool emitC)
  ]
  Ffi.sha256Str sharedKeyPayload.compress

private def tryLoadCacheEntry (cacheDir : System.FilePath) (name srcSha baseHash cacheKey : String)
    (splitModule skipC : Bool) : IO (Option (Lean.Json × ProofAudit.ModuleArtifactDigests)) := do
  let cachedOlean := cacheDir / (cacheKey ++ ".olean")
  let cachedIlean := cacheDir / (cacheKey ++ ".ilean")
  let cachedC     := cacheDir / (cacheKey ++ ".c")
  let cachedAdm   := cacheDir / (cacheKey ++ ".admission.json")
  if !(← completeLeanModule cachedOlean splitModule) || !(← cachedIlean.pathExists) || !(← cachedAdm.pathExists) then
    return none
  if !skipC && !(← cachedC.pathExists) then
    return none
  try
    let admJson ← Toolchain.loadJson cachedAdm
    match ← ProofAudit.collectModuleArtifactDigests cachedOlean cachedC skipC with
    | .ok digests =>
      if ProofAudit.validateAdmissionReceiptJson admJson name srcSha digests baseHash cacheKey then
        return some (admJson, digests)
      else
        return none
    | .error _ => return none
  catch _ => return none

private structure PendingLeanJob where
  name            : String
  mod             : Module
  root            : System.FilePath
  rel             : String
  srcSha          : String
  olean           : System.FilePath
  ilean           : System.FilePath
  cfile           : System.FilePath
  sp              : System.FilePath
  stampBaseFields : List (String × Lean.Json)
  depArtPairs     : Array (String × Lean.Json)
  cacheKey        : String
  proofOnly       : Bool
  skipC           : Bool
  splitModule     : Bool
  deriving Inhabited

private structure InFlightLeanJob where
  job     : PendingLeanJob
  threads : Nat
  task    : Task (Except IO.Error Toolchain.RunLeanResult)

/-- Ensure Lean runtime `.olean` base inputs exist without requiring Emscripten `em-cache`
    (used by `lakeport check` and `CheckDaemon`, which never invoke `emcc`). -/
def ensureLeanInputs : IO System.FilePath := do
  let (_, _, _, oleanBase) ← Toolchain.ensureDirs
  if !(← oleanBase.pathExists) then
    throw <| IO.userError s!"Runtime module directory does not exist: {oleanBase}"
  pure oleanBase

private def stepCompileLeanLocked (st0 : PipelineState)
    (workerBudget : LeanScheduler.WorkerBudgetDecision)
    (memHeadroomHintMiB : Option Nat)
    (waves : Array (Array String)) : IO (Except CliError PipelineState) := do
  let t0 ← Ffi.nowMs
  let mut st := st0
  let oleanBase ← if st.emitC then Toolchain.ensureInputs else ensureLeanInputs
  let baseInputs ← Toolchain.walkTree oleanBase
  let baseHash := Ffi.sha256Str (Lean.Json.mkObj
    (baseInputs.toList.map fun (path, hash) => (path, .str hash))).compress
  IO.FS.createDirAll st.oleanDir
  IO.FS.createDirAll st.cDir
  let stampsDir := st.buildDir / "stamps"
  IO.FS.createDirAll stampsDir

  -- Lean resolves each top-level package namespace from the first matching search root.
  -- When no compiled module shares a top-level namespace with `oleanBase`, use split
  -- `LEAN_PATH = [st.oleanDir, oleanBase]` directly instead of copying 191 MB per app.
  let baseTopNames : Std.HashSet String := baseInputs.foldl (init := {}) fun acc (rel, _) =>
    let firstSeg := (rel.splitOn "/").headD rel
    let top :=
      if firstSeg.endsWith ".olean.private" then strTake firstSeg (firstSeg.length - 14)
      else if firstSeg.endsWith ".olean.server" then strTake firstSeg (firstSeg.length - 13)
      else if firstSeg.endsWith ".olean" then strTake firstSeg (firstSeg.length - 6)
      else if firstSeg.endsWith ".ilean" then strTake firstSeg (firstSeg.length - 6)
      else if firstSeg.endsWith ".ir.sig" then strTake firstSeg (firstSeg.length - 7)
      else if firstSeg.endsWith ".ir" then strTake firstSeg (firstSeg.length - 3)
      else firstSeg
    acc.insert top
  let needsBaseStaging := st.order.any fun modName =>
    baseTopNames.contains ((modName.splitOn ".").headD modName)
  let removedArtifacts ← pruneModuleArtifacts st stampsDir (if needsBaseStaging then baseInputs.map (·.1) else #[])
  if needsBaseStaging then
    for (rel, expected) in baseInputs do
      let dst := st.oleanDir / rel
      let unchanged ← if ← dst.pathExists then pure ((← Ffi.sha256File dst.toString) == expected) else pure false
      if !unchanged then
        if let some parent := dst.parent then IO.FS.createDirAll parent
        Toolchain.copyFileVerified (oleanBase / rel) dst
      if (← Ffi.sha256File dst.toString) != expected then
        return .error (.toolError s!"runtime module staging changed: {rel}")

  let extraOleanDirs : Array System.FilePath := if needsBaseStaging then #[] else #[oleanBase]
  let leanSearchDirs : Array System.FilePath := if needsBaseStaging then #[st.oleanDir] else #[st.oleanDir, oleanBase]

  let disableSharedCache := ((← IO.getEnv "LAKEPORT_NO_SHARED_LEAN_CACHE").getD "") == "1"
  if !disableSharedCache then
    IO.FS.createDirAll sharedLeanCacheDir
  let prebuiltDirs ← if disableSharedCache then pure #[] else prebuiltSdkCacheDirs

  let pinsPairs ← Toolchain.snapshotActiveLeanPins
  let pinsJson := Lean.Json.mkObj (pinsPairs.toList.map fun (k, v) => (k, Lean.Json.str v))
  let portablePinsJson := Lean.Json.mkObj (pinsPairs.toList.map fun (k, v) => (portablePinKey k, Lean.Json.str v))
  let allowedAxJson := Lean.Json.arr (ProofAudit.allowedStandardAxiomNames.map Lean.Json.str)

  let linkClosure : Array String :=
    if st.rootMod.isSome then computeClosure st rootModuleName else #[]

  let mut rowMap : Std.HashMap String Lean.Json := {}
  let mut admissionRowMap : Std.HashMap String Lean.Json := {}
  let mut proofOnlyNames : Array String := #[]
  let mut artifactBuildKeys : Std.HashMap String String := {}
  let mut compiledJobs : Array (PendingLeanJob × Toolchain.RunLeanResult × ProofAudit.ModuleArtifactDigests) := #[]

  -- Build internal dependency counts & reverse dependency lists for dynamic ready-queue scheduling
  -- over the upfront-validated DAG (`planAndValidateLeanWaves`).
  let mut remainingDeps : Std.HashMap String Nat := {}
  let mut revDeps : Std.HashMap String (Array String) := {}
  let mut readyToCheck : Array String := #[]
  for name in st.order do
    let mut cnt : Nat := 0
    for d in st.deps.getD name #[] do
      if st.allModules.contains d then
        cnt := cnt + 1
        revDeps := revDeps.insert d ((revDeps.getD d #[]).push name)
    remainingDeps := remainingDeps.insert name cnt
    if cnt == 0 then
      readyToCheck := readyToCheck.push name

  let mut readyMisses : Array PendingLeanJob := #[]
  let mut inFlight : Array InFlightLeanJob := #[]
  let mut inFlightThreads : Nat := 0
  let mut anyFailed := false
  let mut firstIoError : Option String := none
  let mut firstBuildFailName : Option String := none
  let mut firstFailureWasIo := false
  let mut setupError : Option CliError := none

  let checkModuleOrQueueMiss
      (name : String)
      (stRef : IO.Ref PipelineState)
      (artKeysRef : IO.Ref (Std.HashMap String String))
      (rowMapRef : IO.Ref (Std.HashMap String Lean.Json))
      (admMapRef : IO.Ref (Std.HashMap String Lean.Json))
      (proofOnlyRef : IO.Ref (Array String)) : IO (Except CliError (Option PendingLeanJob)) := do
    let curSt ← stRef.get
    let m ← match curSt.allModules.get? name with
      | some m => pure m
      | none => return .error (.toolError s!"validated schedule references unknown module: {name}")
    let (root, rel) := moduleSourceLoc curSt m
    let src := root / rel
    let olean := curSt.oleanDir / (m.rel ++ ".olean")
    let ilean := curSt.oleanDir / (m.rel ++ ".ilean")
    let cfile := curSt.cDir / (name ++ ".c")

    let isUnreferencedLeaf :=
      if curSt.rootMod.isSome then !linkClosure.contains name
      else !(curSt.order.any fun other => (curSt.deps.getD other #[]).contains name)
    let srcText ← IO.FS.readFile src
    let splitModule := (← parseLeanHeaderInfo srcText src.toString).isModule
    let proofOnly := (m.kind == "lean") && isUnreferencedLeaf && isProofOnlyLeanText srcText
    if proofOnly then
      proofOnlyRef.modify (·.push name)
    let isSdkMod := curSt.packages.any fun p => p.isSdk && p.root == m.pkgRoot
    -- Always emit C for SDK modules so `lakeport build` reuses them directly from shared/prebuilt cache.
    let effEmitC := !proofOnly && (curSt.emitC || isSdkMod)
    let skipC := !effEmitC

    let artKeys ← artKeysRef.get
    let mut depPairs : Array (String × Lean.Json) := #[]
    let mut depArtPairs : Array (String × Lean.Json) := #[]
    for d in curSt.deps.getD name #[] do
      match curSt.allModules.get? d with
      | none =>
        if curSt.base.contains d then
          continue
        else
          return .error (.toolError s!"missing dependency module metadata: {name} imports {d}")
      | some dm =>
        let depOlean := curSt.oleanDir / (dm.rel ++ ".olean")
        let depDigests ← match ← ProofAudit.collectModuleArtifactDigests depOlean depOlean true with
          | .ok dg => pure dg
          | .error msg =>
            return .error (.toolError s!"invalid dependency artifacts for {d} (imported by {name}): {msg}")
        let depArtifactJson := Lean.Json.mkObj [
          ("olean_sha256", .str depDigests.oleanSha256),
          ("split_module", .bool depDigests.splitModule),
          ("companions_sha256", depDigests.companionsJson)
        ]
        depPairs := depPairs.push (d, depArtifactJson)
        match artKeys.get? d with
        | some key => depArtPairs := depArtPairs.push (d, .str key)
        | none => return .error (.toolError s!"missing dependency compilation identity: {name} imports {d}")

    let srcSha ← Ffi.sha256File src.toString
    let mkStampBase (withC : Bool) : List (String × Lean.Json) := [
      ("schema", .str "lakeport-lean-stamp/6"),
      ("proof_admission_policy", .str ProofAudit.admissionPolicyId),
      ("trust_boundary", .str ProofAudit.admissionTrustBoundary),
      ("allowed_axioms", allowedAxJson),
      ("import_mode", .str ProofAudit.admissionImportMode),
      ("runtime_base_sha256", .str baseHash),
      ("source_sha256", .str srcSha),
      ("deps", Lean.Json.mkObj depPairs.toList),
      ("dependency_build_keys", Lean.Json.mkObj depArtPairs.toList),
      ("pins", portablePinsJson),
      ("root", .str root.toString),
      ("rel", .str rel),
      ("proof_only", .bool proofOnly),
      ("emit_c", .bool withC)
    ]
    let cacheKeyWithC := computeSharedCacheKey allowedAxJson baseHash srcSha depPairs depArtPairs portablePinsJson rel proofOnly true
    let cacheKeyNoC := computeSharedCacheKey allowedAxJson baseHash srcSha depPairs depArtPairs portablePinsJson rel proofOnly false
    let cacheKey := if effEmitC then cacheKeyWithC else cacheKeyNoC
    let stampBaseFields := mkStampBase effEmitC
    let sp := stampsDir / (name ++ ".json")

    -- 1. Check local stamp (a full-C stamp satisfies both `emitC = true` and `emitC = false`).
    let tryLocalStamp (withC : Bool) : IO (Option (Lean.Json × ProofAudit.ModuleArtifactDigests × Bool)) := do
      let localSkipC := !withC
      let cReady ← if localSkipC then pure true else cfile.pathExists
      if !((← sp.pathExists) && (← completeLeanModule olean splitModule) && (← ilean.pathExists) && cReady) then
        return none
      try
        let prev ← Toolchain.loadJson sp
        match prev.getObjVal? "admission" with
        | .ok prevAdm =>
          let expectedStamp := Lean.Json.mkObj (mkStampBase withC ++ [("admission", prevAdm)])
          if prev == expectedStamp then
            let wantKey := if withC then cacheKeyWithC else cacheKeyNoC
            match ← ProofAudit.collectModuleArtifactDigests olean cfile localSkipC with
            | .ok actualDigests =>
              if ProofAudit.validateAdmissionReceiptJson prevAdm name srcSha actualDigests baseHash wantKey then
                return some (prevAdm, actualDigests, withC)
              else
                return none
            | .error _ => return none
          else
            return none
        | .error _ => return none
      catch _ => return none

    let localHit? ←
      if effEmitC then tryLocalStamp true
      else
        match ← tryLocalStamp true with
        | some hit => pure (some hit)
        | none => tryLocalStamp false

    if let some (localAdm, actualDigests, hitWithC) := localHit? then
      if proofOnly && (← cfile.pathExists) then IO.FS.removeFile cfile
      let cSz ← if !hitWithC then pure 0 else pure (← IO.FS.readBinFile cfile).size
      artKeysRef.modify (·.insert name (mkArtifactBuildKey actualDigests depArtPairs))
      admMapRef.modify (·.insert name (Lean.Json.mkObj [
        ("admitted", .bool true),
        ("receipt_source", .str "local_stamp"),
        ("olean_sha256", .str actualDigests.oleanSha256),
        ("split_module", .bool actualDigests.splitModule),
        ("companions_sha256", actualDigests.companionsJson),
        ("c_sha256", .str actualDigests.cSha256),
        ("receipt", localAdm)
      ]))
      rowMapRef.modify (·.insert name (Lean.Json.mkObj [
        ("cached", .bool true),
        ("proof_only", .bool proofOnly),
        ("c_emitted", .bool hitWithC),
        ("c_bytes", .num cSz),
        ("olean_sha256", .str actualDigests.oleanSha256),
        ("split_module", .bool actualDigests.splitModule),
        ("companions_sha256", actualDigests.companionsJson),
        ("c_sha256", .str actualDigests.cSha256),
        ("proof_admission", localAdm)
      ]))
      return .ok (none : Option PendingLeanJob)

    -- 2. Check cross-project shared cache + read-only prebuilt SDK olean cache directories.
    let cacheSources : Array (System.FilePath × String) :=
      if disableSharedCache then #[]
      else #[(sharedLeanCacheDir, "shared_cache")] ++ prebuiltDirs.map (·, "prebuilt_sdk_cache")
    let mut remoteHit? : Option (System.FilePath × String × String × Bool × Lean.Json × ProofAudit.ModuleArtifactDigests) := none
    for (dir, srcLabel) in cacheSources do
      if remoteHit?.isSome then break
      -- Prefer a full-C entry (so prebuilt SDK caches & prior `build` runs satisfy `check` directly).
      if !proofOnly then
        if let some (admJ, dg) ← tryLoadCacheEntry dir name srcSha baseHash cacheKeyWithC splitModule false then
          remoteHit? := some (dir, srcLabel, cacheKeyWithC, true, admJ, dg)
          break
      if skipC then
        if let some (admJ, dg) ← tryLoadCacheEntry dir name srcSha baseHash cacheKeyNoC splitModule true then
          remoteHit? := some (dir, srcLabel, cacheKeyNoC, false, admJ, dg)
          break

    if let some (hitDir, srcLabel, hitKey, hitWithC, sharedAdmJson, sharedDigests) := remoteHit? then
      let hitSkipC := !hitWithC
      let sharedOlean := hitDir / (hitKey ++ ".olean")
      let sharedIlean := hitDir / (hitKey ++ ".ilean")
      let sharedC     := hitDir / (hitKey ++ ".c")
      if let some par := olean.parent then IO.FS.createDirAll par
      for f in leanCompanions olean true do
        if ← f.pathExists then IO.FS.removeFile f
      Toolchain.copyFileVerified sharedOlean olean
      for (sComp, dComp) in (leanCompanions sharedOlean sharedDigests.splitModule).zip
          (leanCompanions olean sharedDigests.splitModule) do
        Toolchain.copyFileVerified sComp dComp
      if ← sharedIlean.pathExists then Toolchain.copyFileVerified sharedIlean ilean
      if hitSkipC then
        if ← cfile.pathExists then IO.FS.removeFile cfile
      else
        Toolchain.copyFileVerified sharedC cfile
      let copiedDigests ← match ← ProofAudit.collectModuleArtifactDigests olean cfile hitSkipC with
        | .ok d => pure d
        | .error msg =>
          return .error (.toolError s!"{srcLabel} artifact collection failed after copy for {name}: {msg}")
      if !ProofAudit.validateAdmissionReceiptJson sharedAdmJson name srcSha copiedDigests baseHash hitKey then
        return .error (.toolError s!"{srcLabel} admission receipt mismatch after copy for {name}")
      let fullStamp := Lean.Json.mkObj (mkStampBase hitWithC ++ [("admission", sharedAdmJson)])
      Toolchain.saveJson sp fullStamp
      let cSz ← if hitSkipC then pure 0 else pure (← IO.FS.readBinFile cfile).size
      artKeysRef.modify (·.insert name (mkArtifactBuildKey copiedDigests depArtPairs))
      admMapRef.modify (·.insert name (Lean.Json.mkObj [
        ("admitted", .bool true),
        ("receipt_source", .str srcLabel),
        ("olean_sha256", .str copiedDigests.oleanSha256),
        ("split_module", .bool copiedDigests.splitModule),
        ("companions_sha256", copiedDigests.companionsJson),
        ("c_sha256", .str copiedDigests.cSha256),
        ("receipt", sharedAdmJson)
      ]))
      rowMapRef.modify (·.insert name (Lean.Json.mkObj [
        ("cached", .bool true),
        ("shared_cache", .bool (srcLabel == "shared_cache")),
        ("prebuilt_sdk_cache", .bool (srcLabel == "prebuilt_sdk_cache")),
        ("proof_only", .bool proofOnly),
        ("c_emitted", .bool hitWithC),
        ("c_bytes", .num cSz),
        ("olean_sha256", .str copiedDigests.oleanSha256),
        ("split_module", .bool copiedDigests.splitModule),
        ("companions_sha256", copiedDigests.companionsJson),
        ("c_sha256", .str copiedDigests.cSha256),
        ("proof_admission", sharedAdmJson)
      ]))
      return .ok none

    if let some par := olean.parent then IO.FS.createDirAll par
    for f in #[olean, ilean, cfile] ++ leanCompanions olean true do
      if ← f.pathExists then IO.FS.removeFile f
    return .ok (some {
      name, mod := m, root, rel, srcSha, olean, ilean, cfile, sp,
      stampBaseFields, depArtPairs, cacheKey, proofOnly, skipC, splitModule
    })

  let stRef ← IO.mkRef st
  let artKeysRef ← IO.mkRef artifactBuildKeys
  let rowMapRef ← IO.mkRef rowMap
  let admMapRef ← IO.mkRef admissionRowMap
  let proofOnlyRef ← IO.mkRef proofOnlyNames

  while !readyToCheck.isEmpty || !readyMisses.isEmpty || !inFlight.isEmpty do
    -- 1. Drain newly-ready modules through cache lookup (unlocking downstream cache hits immediately).
    if !anyFailed && setupError.isNone then
      while !readyToCheck.isEmpty do
        let name := readyToCheck[0]!
        readyToCheck := readyToCheck.extract 1 readyToCheck.size
        match ← checkModuleOrQueueMiss name stRef artKeysRef rowMapRef admMapRef proofOnlyRef with
        | .error e =>
          setupError := some e
          anyFailed := true
          break
        | .ok none =>
          -- Cache hit: unlock ready reverse dependents immediately.
          for rev in revDeps.getD name #[] do
            let prevRem := remainingDeps.getD rev 0
            let nextRem := prevRem - 1
            remainingDeps := remainingDeps.insert rev nextRem
            if nextRem == 0 then
              readyToCheck := readyToCheck.push rev
        | .ok (some job) =>
          readyMisses := readyMisses.push job

    -- 2. Launch ready misses up to `workerBudget.workers`, adapting per-job `-j` threads within the budget.
    if !anyFailed && setupError.isNone then
      if ← Toolchain.isCompileCancelled then
        firstFailureWasIo := true
        anyFailed := true
        if firstIoError.isNone then
          firstIoError := some "compile cancelled"
    if !anyFailed && setupError.isNone then
      let curSt ← stRef.get
      while inFlight.size < workerBudget.workers && inFlightThreads < workerBudget.workers && !readyMisses.isEmpty do
        if ← Toolchain.isCompileCancelled then
          firstFailureWasIo := true
          anyFailed := true
          if firstIoError.isNone then
            firstIoError := some "compile cancelled"
          break
        let job := readyMisses[0]!
        readyMisses := readyMisses.extract 1 readyMisses.size
        let availSlots := workerBudget.workers - inFlight.size
        let availThreads := workerBudget.workers - inFlightThreads
        let plannedCount := Nat.min availSlots (readyMisses.size + 1)
        -- Allocate unused budget threads to solo/few bottleneck modules while keeping sum(-j) <= workerBudget.workers.
        let jobThreads :=
          if workerBudget.workers > 1 && plannedCount < availThreads then
            Nat.max 1 (availThreads / Nat.max 1 plannedCount)
          else
            1
        let args :=
          if job.skipC then
            #["--json", "--root=" ++ job.root.toString, "-o", job.olean.toString, "-i", job.ilean.toString, job.rel]
          else
            #["--json", "--root=" ++ job.root.toString, "-o", job.olean.toString, "-i", job.ilean.toString, "-c", job.cfile.toString, job.rel]
        let logFile := curSt.buildDir / "logs" / s!"lean-{job.name}.log"
        try
          let task ← IO.asTask (prio := .dedicated) (Toolchain.runLeanUnlocked args leanSearchDirs job.root (some logFile) 900 jobThreads)
          inFlight := inFlight.push { job, threads := jobThreads, task }
          inFlightThreads := inFlightThreads + jobThreads
        catch e =>
          if !anyFailed then
            firstFailureWasIo := true
          anyFailed := true
          if firstIoError.isNone then
            firstIoError := some s!"lean worker spawn ({job.name}): {e}"
          cleanModuleOutputs job.sp job.olean job.ilean job.cfile
          break

    -- 3. Poll/await finished workers; when failing, drain ALL in-flight tasks before exiting lock scope.
    if inFlight.isEmpty then
      if anyFailed || setupError.isSome then
        break
    else
      let mut finishedIdxs : Array Nat := #[]
      if anyFailed || setupError.isSome then
        -- Settle every remaining in-flight worker before returning or releasing locks.
        for i in [0:inFlight.size] do
          finishedIdxs := finishedIdxs.push i
      else
        let mut idx : Nat := 0
        for entry in inFlight do
          if ← IO.hasFinished entry.task then
            finishedIdxs := finishedIdxs.push idx
          idx := idx + 1
        if finishedIdxs.isEmpty then
          IO.sleep 15
          continue

      let mut nextInFlight : Array InFlightLeanJob := #[]
      let mut nextThreads : Nat := 0
      let mut entryIdx : Nat := 0
      for entry in inFlight do
        let i := entryIdx
        entryIdx := entryIdx + 1
        if !finishedIdxs.contains i then
          nextInFlight := nextInFlight.push entry
          nextThreads := nextThreads + entry.threads
        else
          let waitRes ← IO.wait entry.task
          let job := entry.job
          match waitRes with
          | .error ioErr =>
            if !anyFailed then
              firstFailureWasIo := true
            anyFailed := true
            if firstIoError.isNone then
              firstIoError := some s!"lean worker ({job.name}): {ioErr}"
            cleanModuleOutputs job.sp job.olean job.ilean job.cfile
          | .ok runRes =>
            let curSt ← stRef.get
            let mut updatedSt := curSt
            let mut jobHadErrDiag := false
            for line in runRes.output.splitOn "\n" do
              let trimmed := strTrimStart line
              if trimmed.startsWith "{" then
                if let .ok msgJson := Lean.Json.parse trimmed then
                  if let some d ← mapLeanDiag updatedSt job.mod msgJson then
                    if d.severity == "error" then
                      jobHadErrDiag := true
                      updatedSt := { updatedSt with diags := updatedSt.diags.push d }
            if runRes.exitCode != 0 then
              anyFailed := true
              if firstBuildFailName.isNone then
                firstBuildFailName := some job.name
              if !jobHadErrDiag then
                let disp ← relDisplay job.mod.source
                let tail := if runRes.output.length > 2000 then strDrop runRes.output (runRes.output.length - 2000) else runRes.output
                let errMsg := s!"lean exited {runRes.exitCode}: {tail}"
                updatedSt := { updatedSt with diags := updatedSt.diags.push {
                  file := disp, line := 1, col := 1, message := errMsg, code := "lean", severity := "error",
                  hint := LpTsx.diagHintText? errMsg #[] } }
              stRef.set updatedSt
              cleanModuleOutputs job.sp job.olean job.ilean job.cfile
            else
              stRef.set updatedSt
              match ← ProofAudit.collectModuleArtifactDigests job.olean job.cfile job.skipC with
              | .error msg =>
                if !anyFailed then
                  firstFailureWasIo := true
                anyFailed := true
                if firstIoError.isNone then
                  firstIoError := some s!"proof-admission artifact digest collection failed for {job.name}: {msg}"
                cleanModuleOutputs job.sp job.olean job.ilean job.cfile
              | .ok digests =>
                artKeysRef.modify (·.insert job.name (mkArtifactBuildKey digests job.depArtPairs))
                compiledJobs := compiledJobs.push (job, runRes, digests)
                let padName := job.name ++ String.ofList (List.replicate (if job.name.length < 32 then 32 - job.name.length else 1) ' ')
                let tag :=
                  if job.proofOnly then " [proof-only, 0 B C]"
                  else if job.skipC then " [check-only]"
                  else ""
                logLine updatedSt s!"  lean {padName} {runRes.seconds}s{tag}"
                if !anyFailed && setupError.isNone then
                  for rev in revDeps.getD job.name #[] do
                    let prevRem := remainingDeps.getD rev 0
                    let nextRem := prevRem - 1
                    remainingDeps := remainingDeps.insert rev nextRem
                    if nextRem == 0 then
                      readyToCheck := readyToCheck.push rev
      inFlight := nextInFlight
      inFlightThreads := nextThreads

  st ← stRef.get
  rowMap ← rowMapRef.get
  admissionRowMap ← admMapRef.get
  proofOnlyNames ← proofOnlyRef.get

  -- Single batched compiled-.olean transitive axiom-closure proof admission across ALL
  -- newly-compiled modules BEFORE any local stamp write or shared cache publish.
  let mut firstAdmissionFailName : Option String := none
  if !compiledJobs.isEmpty then
    let compiledModNames := compiledJobs.map (·.1.name)
    let auditRecords ← match ← ProofAudit.auditCompiledModules st.oleanDir compiledModNames Toolchain.libLeanDir extraOleanDirs with
      | .ok recs => pure recs
      | .error msg =>
        for (job, _, _) in compiledJobs do
          cleanModuleOutputs job.sp job.olean job.ilean job.cfile
        return .error (.toolError msg)
    let mut auditByMod : Std.HashMap String ProofAudit.ModuleAuditRecord := {}
    for rec in auditRecords do
      auditByMod := auditByMod.insert rec.moduleName rec

    -- Mark directly unadmitted modules and propagate to any compiled transitive reverse dependents.
    let mut rejectedSet : Std.HashSet String := {}
    for (job, _, _) in compiledJobs do
      let auditRec := auditByMod.getD job.name {
        moduleName := job.name
        checkedConstants := 0
        observedStandardAxioms := #[]
        violations := #[]
        missingModule := true
      }
      if !auditRec.isAdmitted then
        if firstAdmissionFailName.isNone then
          firstAdmissionFailName := some job.name
        let disp ← relDisplay job.mod.source
        st := pushErr st disp 1 1 (ProofAudit.formatModuleViolation auditRec) "proof-admission"
        rejectedSet := rejectedSet.insert job.name

    if !rejectedSet.isEmpty then
      let mut q : Array String := rejectedSet.toArray
      let mut qi : Nat := 0
      while qi < q.size do
        let cur := q[qi]!
        qi := qi + 1
        for rev in revDeps.getD cur #[] do
          if !rejectedSet.contains rev then
            rejectedSet := rejectedSet.insert rev
            q := q.push rev

    for (job, runRes, digests) in compiledJobs do
      if rejectedSet.contains job.name then
        cleanModuleOutputs job.sp job.olean job.ilean job.cfile
        continue
      let auditRec := auditByMod.get! job.name
      let admissionReceipt := ProofAudit.mkAdmissionReceiptJson job.name job.srcSha digests baseHash job.cacheKey auditRec
      let (cSz, sorryCnt, initCnt) ←
        if job.skipC then
          pure (0, 0, 0)
        else
          let cbytes ← IO.FS.readBinFile job.cfile
          let ctext ← IO.FS.readFile job.cfile
          pure (cbytes.size, countSubstrStr ctext "sorryAx", countInitLeanOrLakeCalls ctext)

      if !disableSharedCache then
        let pid ← Ffi.nowMs
        let sharedOleanTarget := sharedLeanCacheDir / (job.cacheKey ++ ".olean")
        for (src, dst) in (leanCompanions job.olean digests.splitModule).zip
            (leanCompanions sharedOleanTarget digests.splitModule) do
          let tmp := System.FilePath.mk (dst.toString ++ s!".{pid}.tmp")
          Toolchain.copyFileVerified src tmp
          IO.FS.rename tmp dst
        let tmpO := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.olean.tmp"
        Toolchain.copyFileVerified job.olean tmpO
        IO.FS.rename tmpO sharedOleanTarget
        if ← job.ilean.pathExists then
          let tmpI := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.ilean.tmp"
          Toolchain.copyFileVerified job.ilean tmpI
          IO.FS.rename tmpI (sharedLeanCacheDir / (job.cacheKey ++ ".ilean"))
        if !job.skipC then
          let tmpC := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.c.tmp"
          Toolchain.copyFileVerified job.cfile tmpC
          IO.FS.rename tmpC (sharedLeanCacheDir / (job.cacheKey ++ ".c"))
        -- Atomically publish `.admission.json` LAST after all referenced artifacts are in place.
        let tmpA := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.admission.json.tmp"
        Toolchain.saveJson tmpA admissionReceipt
        IO.FS.rename tmpA (sharedLeanCacheDir / (job.cacheKey ++ ".admission.json"))

      admissionRowMap := admissionRowMap.insert job.name (Lean.Json.mkObj [
        ("admitted", .bool true),
        ("receipt_source", .str "compiled_audit"),
        ("olean_sha256", .str digests.oleanSha256),
        ("split_module", .bool digests.splitModule),
        ("companions_sha256", digests.companionsJson),
        ("c_sha256", .str digests.cSha256),
        ("receipt", admissionReceipt)
      ])
      rowMap := rowMap.insert job.name (Lean.Json.mkObj [
        ("cached", .bool false),
        ("proof_only", .bool job.proofOnly),
        ("c_emitted", .bool (!job.skipC)),
        ("seconds", jsonFloat runRes.seconds),
        ("argv", .arr (runRes.argv.map Lean.Json.str)),
        ("olean_sha256", .str digests.oleanSha256),
        ("split_module", .bool digests.splitModule),
        ("companions_sha256", digests.companionsJson),
        ("c_sha256", .str digests.cSha256),
        ("c_bytes", .num cSz),
        ("C_sorryAx", .num sorryCnt),
        ("C_initialize_Lean_or_Lake_calls", .num initCnt),
        ("proof_admission", admissionReceipt)
      ])
      let fullStamp := Lean.Json.mkObj (job.stampBaseFields ++ [("admission", admissionReceipt)])
      Toolchain.saveJson job.sp fullStamp

  if let some err := setupError then
    return .error err
  if anyFailed then
    if firstFailureWasIo then
      if let some msg := firstIoError then
        return .error (.toolError msg)
    let failName := firstBuildFailName.getD "batch"
    return .error (.buildFailed st.diags s!"lean ({failName})")
  if let some failName := firstAdmissionFailName then
    return .error (.buildFailed st.diags s!"proof-admission ({failName})")

  let mut rows : Array (String × Lean.Json) := #[]
  let mut admissionRows : Array (String × Lean.Json) := #[]
  for name in st.order do
    if let some rj := rowMap.get? name then
      rows := rows.push (name, rj)
    if let some aj := admissionRowMap.get? name then
      admissionRows := admissionRows.push (name, aj)

  let t1 ← Ffi.nowMs
  let secs := Float.ofNat (t1 - t0).toNat / 1000.0
  if (← Toolchain.walkTree oleanBase) != baseInputs then
    return .error (.toolError "runtime base changed during Lean compilation")
  let pinsAfterPairs ← Toolchain.snapshotActiveLeanPins
  if pinsPairs != pinsAfterPairs then
    return .error (.toolError "toolchain pins changed during Lean compilation")
  let proofAdmissionSummary := Lean.Json.mkObj [
    ("policy", .str ProofAudit.admissionPolicyId),
    ("trust_boundary_kind", .str ProofAudit.admissionTrustBoundary),
    ("allowed_axioms", .arr (ProofAudit.allowedStandardAxiomNames.map Lean.Json.str)),
    ("import_mode", .str ProofAudit.admissionImportMode),
    ("all_modules_admitted", .bool true),
    ("modules", Lean.Json.mkObj admissionRows.toList),
    ("trust_boundary", .str ProofAudit.admissionTrustBoundaryNote)
  ]
  let leanPhase := Lean.Json.mkObj [
    ("pruned_obsolete_artifacts", .arr (removedArtifacts.map Lean.Json.str)),
    ("runtime_base_sha256", .str baseHash),
    ("runtime_base_staged", .bool needsBaseStaging),
    ("modules", Lean.Json.mkObj rows.toList),
    ("proof_admission", proofAdmissionSummary),
    ("order", .arr (st.order.map Lean.Json.str)),
    ("waves", .arr (waves.map fun w => .arr (w.map Lean.Json.str))),
    ("wave_plan_validated", .bool true),
    ("worker_budget", .num workerBudget.workers),
    ("worker_budget_source", .str workerBudget.source.toLabel),
    ("worker_budget_default_max", .num LeanScheduler.defaultWorkerBudgetPolicy.defaultMax),
    ("worker_budget_hard_max", .num LeanScheduler.defaultWorkerBudgetPolicy.hardMax),
    ("memory_headroom_hint_mib", match memHeadroomHintMiB with | some m => .num m | none => .null),
    ("proof_only_modules", .arr (proofOnlyNames.map Lean.Json.str)),
    ("pins", pinsJson),
    ("pins_after", Lean.Json.mkObj (pinsAfterPairs.toList.map fun (k, v) => (k, Lean.Json.str v))),
    ("locks", .arr (Toolchain.locks.map Lean.Json.str)),
    ("seconds", jsonFloat secs)
  ]
  return .ok (setPhase st "lean" leanPhase)

private def stepCompileLean (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  -- Enforce proved worker budget and checked dependency-wave validation BEFORE acquiring
  -- compile locks, pruning artifacts, or launching any Lean subprocess.
  let (workerBudget, memHeadroomHintMiB) ← match ← resolveLeanWorkerBudget with
    | .ok res => pure res
    | .error e => return .error e
  let waves ← match planAndValidateLeanWaves st0 with
    | .ok ws => pure ws
    | .error e => return .error e
  try
    Toolchain.withCompileLocks do
      stepCompileLeanLocked st0 workerBudget memHeadroomHintMiB waves
  catch e =>
    if Toolchain.isLockTimeoutError e then
      return .error (.lockTimeout e.toString)
    throw e

def stepNatlit (st0 : PipelineState) (outDir : System.FilePath) : IO (Except CliError PipelineState) := do
  IO.FS.createDirAll outDir
  let mut rows : Array (String × Lean.Json) := #[]
  let mut rewrittenNames : Array String := #[]
  for name in st0.order do
    let cPath := st0.cDir / (name ++ ".c")
    if !(← cPath.pathExists) then
      rows := rows.push (name, Lean.Json.mkObj [
        ("proof_only", .bool true),
        ("c_bytes", .num 0),
        ("rewritten", .bool false),
        ("occurrences", .num 0)
      ])
      continue
    let raw ← IO.FS.readBinFile cPath
    let (loweredBytes, occs) ← match WasmNatLit.lowerBytes raw with
      | .ok r => pure r
      | .error msg => return .error (.toolError s!"wasm32 natlit lowering failed on {name}.c: {msg}")
    let rewritten := !occs.isEmpty
    let postJson ←
      if !rewritten then
        pure (Lean.Json.mkObj [("in_range_calls", .num 0)])
      else
        let aud := WasmNatLit.auditBytes raw loweredBytes occs
        if !aud.inverseTransformReproducesInput || aud.remainingInRangeCallsOutsideHelpers != 0 then
          return .error (.toolError s!"wasm32 natlit audit failed on {name}.c")
        rewrittenNames := rewrittenNames.push name
        pure aud.toJson
    let wPath := outDir / (name ++ ".w32.c")
    let shouldWrite ←
      if ← wPath.pathExists then
        pure ((← IO.FS.readBinFile wPath) != loweredBytes)
      else
        pure true
    if shouldWrite then
      IO.FS.writeBinFile wPath loweredBytes
    let ge63 := WasmNatLit.ge2Pow63Literals raw
    let uniqVals := occs.foldl (init := (#[] : Array Nat)) fun acc o =>
      if acc.contains o.value then acc else acc.push o.value
    rows := rows.push (name, Lean.Json.mkObj [
      ("input_sha256", .str (Ffi.sha256Bytes raw)),
      ("output_sha256", .str (Ffi.sha256Bytes loweredBytes)),
      ("rewritten", .bool rewritten),
      ("occurrences", .num occs.size),
      ("values", .arr (uniqVals.map jsonNat)),
      ("post_checks", postJson),
      ("ge_2_63_literals", .arr (ge63.map jsonNat))
    ])
  let natlitPhase := Lean.Json.mkObj [
    ("tool", .str "LakeportCli.WasmNatLit (pure Lean 4.35)"),
    ("functions_used", .arr #[.str "lowerBytes", .str "auditBytes"]),
    ("files", Lean.Json.mkObj rows.toList),
    ("rewritten_files", .arr ((Toolchain.sortByteOrder rewrittenNames).map Lean.Json.str))
  ]
  return .ok (setPhase st0 "natlit" natlitPhase)

def buildReportJson (st : PipelineState) (timings : Array Pipeline.PhaseTiming := #[]) : Lean.Json :=
  let pkgArr := st.packages.map fun p =>
    Lean.Json.mkObj [
      ("name", .str p.name),
      ("root", .str p.root.toString),
      ("srcDir", .str p.srcDir.toString),
      ("sdk", .bool p.isSdk),
      ("lakeport", p.lakeport.rawJson),
      ("requires", .arr (p.requires.map fun d => Lean.Json.str d.name))
    ]
  Lean.Json.mkObj [
    ("target", .str st.target),
    ("project", .str st.app.root.toString),
    ("packages", .arr pkgArr),
    ("pipeline", Lean.Json.mkObj [
      ("command", .str st.command),
      ("mode", .str st.config.mode),
      ("plugins", .arr (st.pipeline.pluginNames.map .str)),
      ("tailwindActive", .bool st.tailwindActive),
      ("publicEnvKeys", .arr ((st.config.env.publicVars.map (·.1)).map .str)),
      ("envFiles", .arr (st.config.env.loadedFiles.map .str))
    ]),
    ("phase_timings", .arr (timings.map Pipeline.PhaseTiming.toJson)),
    ("phases", Lean.Json.mkObj st.phases.toList)
  ]

def finalizeResult (st : PipelineState) (distDir : System.FilePath := "")
    (timings : Array Pipeline.PhaseTiming := #[]) : BuildResult :=
  let linkMods := if st.rootMod.isSome then computeClosure st rootModuleName else #[]
  {
    app := st.app
    packages := st.packages
    target := st.target
    order := st.order
    linkModules := linkMods
    diags := st.diags
    cssOutDir := st.cssOutDir
    bundleCssSha256 := st.bundleCssSha256
    bundleLpcssSha256 := st.bundleLpcssSha256
    distDir := distDir
    tailwindActive := st.tailwindActive
    phaseTimings := timings
    config := some st.config
    reportJson := buildReportJson st timings
  }

/-- Run front-end discovery, CSS loading, `.lp` lowering, CSS bundling, generated root, and import DAG
    construction without compiling Lean modules yet. Used by both `runCheckPipeline` and `CheckDaemon`. -/
def prepareCheckPipeline (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  match ← resolveLeanWorkerBudget with
  | .ok _ => pure ()
  | .error e => return .error e
  let st1 ← match ← stepDiscover st0 with | .ok s => pure s | .error e => return .error e
  let st2 ← match ← stepLoadGlobals st1 with | .ok s => pure s | .error e => return .error e
  let st3 ← match ← stepLower st2 with | .ok s => pure s | .error e => return .error e
  let st4 ← match ← stepBundle st3 with | .ok s => pure s | .error e => return .error e
  let st5 ← match ← stepRootModule st4 with | .ok s => pure s | .error e => return .error e
  stepGraph st5

def compilePreparedPipeline (st6 : PipelineState) (t0 : UInt64) : IO (Except CliError PipelineState) := do
  let tl0 ← Ffi.nowMs
  Progress.phaseStart "lean" s!"{st6.order.size} module(s)" (if st6.order.size > 0 then "measured 10–30 s cold" else "")
  let st7 ← match ← Progress.withWorkHeartbeat "lean" "lean" s!"{st6.order.size} module(s)" (stepCompileLean st6) with
    | .ok s => pure s
    | .error e =>
      Progress.phaseFailIfOpen "lean"
      return .error e
  let tl1 ← Ffi.nowMs
  st7.pipeline.recordPhase "lean" (tl1 - tl0).toNat s!"{st7.order.size} module(s)"
  let t1 ← Ffi.nowMs
  let secs := Float.ofNat (t1 - t0).toNat / 1000.0
  return .ok (setPhase st7 "check_seconds" (jsonFloat secs))

def runCheckPipeline (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let t0 ← Ffi.nowMs
  let st6 ← match ← prepareCheckPipeline st0 with | .ok s => pure s | .error e => return .error e
  compilePreparedPipeline st6 t0

/-- Resolve the `(rootDir, relPath)` source location of a module inside a prepared `PipelineState`. -/
def preparedModuleSourceLoc (st : PipelineState) (m : Module) : System.FilePath × String :=
  moduleSourceLoc st m

/-- Run `lakeport check <project>` for `target`. -/
def checkProject (projectDir : System.FilePath) (target : String := "web")
    (precheck : Bool := true) (quiet : Bool := false) (emitC : Bool := true) : IO (Except CliError BuildResult) := do
  let st0 ← match ← initPipeline projectDir target precheck false quiet (emitC := emitC) with
    | .ok s => pure s
    | .error e => return .error e
  match ← runCheckPipeline st0 with
  | .error e => return .error e
  | .ok st =>
    let timings ← st.pipeline.getTimings
    return .ok (finalizeResult st "" timings)

def loadHashedUrlMapFromManifest (dist : System.FilePath) : IO (Array (String × String)) := do
  let mp := dist / "asset-manifest.json"
  if !(← mp.pathExists) then return #[]
  let raw ← IO.FS.readFile mp
  let .ok j := Lean.Json.parse raw | return #[]
  let .ok assetsJson := j.getObjVal? "assets" | return #[]
  let mut out : Array (String × String) := #[]
  for (srcRel, entry) in jsonObjToArray assetsJson do
    if let .ok url := entry.getObjValAs? String "url" then
      let origUrl := "/" ++ srcRel
      if origUrl != url then
        out := out.push (srcRel, url)
        out := out.push ("./" ++ srcRel, url)
        out := out.push (origUrl, url)
  return out

structure CssRebundleOutcome where
  cssSha256 : String
  lpcssSha256 : String
  tailwindActive : Bool := false
  elapsedMs : Nat := 0
  timings : Array Pipeline.PhaseTiming := #[]
  deriving Inhabited

/-- Detailed fast CSS-only re-bundler for `lakeport dev` hot-swap (Tailwind v4 + `bundle.css` + `bundle.lpcss`). -/
def rebundleCssDetailed (projectDir : System.FilePath) (distWebOpt : Option System.FilePath := none)
    (target : String := "web") : IO (Except CliError CssRebundleOutcome) := do
  let t0 ← Ffi.nowMs
  let st0 ← match ← initPipeline projectDir target true false true (command := "serve") (release := false) with
    | .ok s => pure s
    | .error e => return .error e
  let st1 ← match ← stepDiscover st0 with | .ok s => pure s | .error e => return .error e
  let st2 ← match ← stepLoadGlobals st1 with | .ok s => pure s | .error e => return .error e
  let st3 ← match ← stepLower st2 with | .ok s => pure s | .error e => return .error e
  let st4 ← match ← stepBundle st3 with | .ok s => pure s | .error e => return .error e
  let dist := distWebOpt.getD (st4.app.root / st4.app.lakeport.outDir / target)
  let mut cssSha := st4.bundleCssSha256
  if ← dist.pathExists then
    let urlMap ← if st4.config.assets.hash then loadHashedUrlMapFromManifest dist else pure #[]
    if urlMap.isEmpty then
      Toolchain.copyFileVerified (st4.cssOutDir / "bundle.css") (dist / "bundle.css")
    else
      let cssText ← IO.FS.readFile (st4.cssOutDir / "bundle.css")
      let rewritten := Assets.rewriteCssAssetUrls cssText urlMap
      IO.FS.writeFile (dist / "bundle.css") rewritten
      cssSha := Ffi.sha256Str rewritten
    Toolchain.copyFileVerified (st4.cssOutDir / "bundle.lpcss") (dist / "bundle.lpcss")
    let cssGz : System.FilePath := (dist / "bundle.css").toString ++ ".gz"
    if ← cssGz.pathExists then
      IO.FS.removeFile cssGz
  let t1 ← Ffi.nowMs
  let timings ← st4.pipeline.getTimings
  return .ok {
    cssSha256 := cssSha
    lpcssSha256 := st4.bundleLpcssSha256
    tailwindActive := st4.tailwindActive
    elapsedMs := (t1 - t0).toNat
    timings
  }

/-- Fast CSS-only re-bundler for `lakeport dev` hot-swap (`bundle.css` + `bundle.lpcss` into `dist/web/`). -/
def rebundleWebCssOnly (projectDir : System.FilePath) (distWebOpt : Option System.FilePath := none) (target : String := "web") :
    IO (Except CliError (String × String)) := do
  match ← rebundleCssDetailed projectDir distWebOpt target with
  | .ok o => return .ok (o.cssSha256, o.lpcssSha256)
  | .error e => return .error e


end LakeportCli.Build
