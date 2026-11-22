import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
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
import LakeportCli.Pipeline
import LakeportCli.Build.Common
import LakeportCli.Build.LeanScheduler

namespace LakeportCli.Build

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
  let receiptPath := Toolchain.closureReleaseDir / "receipt.json"
  let runtimeRows : Array Lean.Json ← do
    if !(← receiptPath.pathExists) then pure #[]
    else
      match Lean.Json.parse (← IO.FS.readFile receiptPath) with
      | .error _ => pure #[]
      | .ok receipt => pure ((receipt.getObjValAs? (Array Lean.Json) "modules").toOption.getD #[])
  let mut suppliedByRuntime : Array String := #[]
  for name in sortedNames do
    let m := modMap.get! name
    if base.contains name then
      let sdk := st.packages.any (fun p => p.isSdk && p.root == m.pkgRoot)
      let mut matchesRuntime := false
      if sdk && m.kind == "lean" then
        let source ← IO.FS.realPath m.source
        let sourceSha ← Ffi.sha256File source.toString
        for row in runtimeRows do
          if (row.getObjValAs? String "module").toOption == some name then
            if let some recordedSource := (row.getObjValAs? String "source").toOption then
              if (← IO.FS.realPath recordedSource) == source &&
                  (row.getObjValAs? String "source_sha256").toOption == some sourceSha then
                matchesRuntime := true
      if matchesRuntime then
        -- This is the exact source which produced the selected runtime module.
        -- Consume the base artifact once; never compile a second overriding copy.
        suppliedByRuntime := suppliedByRuntime.push name
      else
        let disp ← relDisplay m.source
        st := pushErr st disp 1 1 s!"module {name} shadows a module of the Lakeport runtime closure (only exact SDK sources recorded by its receipt may use the base)"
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
        let text ← IO.FS.readFile (root / rel)
        pure (Project.leanHeaderImports text)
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
  let hint := LpTsx.diagHint data bindings
  let lines := data.splitOn "\n"
  let first := lines[0]?.getD ""
  let rest := strDrop data first.length
  let formatted := first ++ hint ++ (rest.replace "\n" "\n    ")
  return some {
    file := fileDisp
    line := sl
    col := sc
    message := formatted
    code := "lean"
    severity := if sev == "error" then "error" else sev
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

/-- Best-effort, explicitly unproved parser for Linux `/proc/meminfo` `MemAvailable:` (MiB). -/
private def parseMemInfoAvailableMiB (text : String) : Option Nat :=
  (text.splitOn "\n").findSome? fun line =>
    if !line.startsWith "MemAvailable:" then
      none
    else
      let rest := strDrop line "MemAvailable:".length
      let toks := (rest.splitOn " ").filter fun tok => !(strTrim tok).isEmpty
      match toks with
      | first :: _ => (LeanScheduler.parseAsciiNat first).map (· / 1024)
      | [] => none

/-- Best-effort, explicitly unproved parser for Linux cgroup v2 path from `/proc/self/cgroup`. -/
private def parseCgroupV2RelPath (text : String) : Option String :=
  (text.splitOn "\n").findSome? fun line =>
    if line.startsWith "0::" then
      some (strTrim (strDrop line 3))
    else
      none

/-- Best-effort, explicitly unproved host memory headroom probe (MiB).
    Returns `none` on non-Linux hosts or if `/proc/meminfo` is unavailable. -/
private def probeHostMemAvailableMiB : IO (Option Nat) := do
  try
    let p : System.FilePath := "/proc/meminfo"
    if !(← p.pathExists) then return none
    return parseMemInfoAvailableMiB (← IO.FS.readFile p)
  catch _ =>
    return none

/-- Best-effort, explicitly unproved Linux cgroup v2 ancestor headroom probe (MiB).
    Checks the process cgroup and every ancestor up to `/sys/fs/cgroup`, returning the
    minimum finite `(memory.max - memory.current) / 1048576` when present, or `none`
    on non-Linux hosts / unbounded cgroups. -/
private def probeCgroupHeadroomMiB : IO (Option Nat) := do
  try
    let procCg : System.FilePath := "/proc/self/cgroup"
    let cgRoot : System.FilePath := "/sys/fs/cgroup"
    if !(← procCg.pathExists) || !(← cgRoot.pathExists) then return none
    let some rel := parseCgroupV2RelPath (← IO.FS.readFile procCg) | return none
    let segs : Array String := ((rel.splitOn "/").filter fun s => !s.isEmpty).toArray
    let mut minHeadroom : Option Nat := none
    for depth in [0:segs.size + 1] do
      let mut dir := cgRoot
      for idx in [0:depth] do
        dir := dir / segs[idx]!
      let maxPath := dir / "memory.max"
      let curPath := dir / "memory.current"
      if (← maxPath.pathExists) && (← curPath.pathExists) then
        let maxRaw ← IO.FS.readFile maxPath
        let curRaw ← IO.FS.readFile curPath
        if let (some maxBytes, some curBytes) :=
            (LeanScheduler.parseAsciiNat maxRaw, LeanScheduler.parseAsciiNat curRaw) then
          let headroomMiB := (maxBytes - curBytes) / 1048576
          minHeadroom := match minHeadroom with
            | none => some headroomMiB
            | some prev => some (Nat.min prev headroomMiB)
    return minHeadroom
  catch _ =>
    return none

/-- Best-effort, explicitly unproved memory headroom hint (MiB) combining host `MemAvailable`
    and any finite Linux cgroup v2 ancestor limit. All Lean worker-budget theorems quantify
    universally over `Option Nat` and do not depend on OS telemetry accuracy. -/
private def probeMemoryHeadroomMiB : IO (Option Nat) := do
  let host ← probeHostMemAvailableMiB
  let cg ← probeCgroupHeadroomMiB
  match host, cg with
  | some h, some c => return some (Nat.min h c)
  | some h, none => return some h
  | none, some c => return some c
  | none, none => return none

/-- Resolve the bounded Lean compiler worker concurrency using the proved pure function
    `LeanScheduler.resolveWorkerBudget`. Fails with a clear diagnostic on invalid
    `LAKEPORT_LEAN_JOBS` values before any subprocess is launched. -/
private def resolveLeanWorkerBudget :
    IO (Except CliError (LeanScheduler.WorkerBudgetDecision × Option Nat)) := do
  let explicitRaw ← IO.getEnv "LAKEPORT_LEAN_JOBS"
  let memHeadroomMiB ← probeMemoryHeadroomMiB
  let input : LeanScheduler.WorkerBudgetInput := { explicitRaw, memHeadroomMiB }
  match LeanScheduler.resolveWorkerBudget LeanScheduler.defaultWorkerBudgetPolicy input with
  | .ok decision => return .ok (decision, memHeadroomMiB)
  | .error err => return .error (.toolError err.toMessage)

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
      let source ← IO.FS.readFile (root / rel)
      let split := ((stripLeanComments source).splitOn "\n").any (fun line => strTrim line == "module")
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

private structure PendingLeanJob where
  name      : String
  mod       : Module
  root      : System.FilePath
  rel       : String
  olean     : System.FilePath
  ilean     : System.FilePath
  cfile     : System.FilePath
  sp        : System.FilePath
  stamp     : Lean.Json
  cacheKey  : String
  proofOnly : Bool
  splitModule : Bool

private def stepCompileLean (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  -- Enforce proved worker budget and checked dependency-wave validation BEFORE acquiring
  -- compile locks, pruning artifacts, or launching any Lean subprocess.
  let (workerBudget, memHeadroomHintMiB) ← match ← resolveLeanWorkerBudget with
    | .ok res => pure res
    | .error e => return .error e
  let waves ← match planAndValidateLeanWaves st0 with
    | .ok ws => pure ws
    | .error e => return .error e
  Toolchain.withCompileLocks do
  let t0 ← Ffi.nowMs
  let mut st := st0
  let oleanBase ← Toolchain.ensureInputs
  let baseInputs ← Toolchain.walkTree oleanBase
  let baseHash := Ffi.sha256Str (Lean.Json.mkObj
    (baseInputs.toList.map fun (path, hash) => (path, .str hash))).compress
  IO.FS.createDirAll st.oleanDir
  IO.FS.createDirAll st.cDir
  let stampsDir := st.buildDir / "stamps"
  IO.FS.createDirAll stampsDir
  let removedArtifacts ← pruneModuleArtifacts st stampsDir (baseInputs.map (·.1))
  -- Lean chooses a package directory from one search root. Stage the verified
  -- base and current project modules together, including split-module companions.
  -- The discovery check prevents any project module from overriding this base.
  for (rel, expected) in baseInputs do
    let dst := st.oleanDir / rel
    let unchanged ← if ← dst.pathExists then pure ((← Ffi.sha256File dst.toString) == expected) else pure false
    if !unchanged then
      if let some parent := dst.parent then IO.FS.createDirAll parent
      Toolchain.copyFileVerified (oleanBase / rel) dst
    if (← Ffi.sha256File dst.toString) != expected then
      return .error (.toolError s!"runtime module staging changed: {rel}")

  let disableSharedCache := ((← IO.getEnv "LAKEPORT_NO_SHARED_LEAN_CACHE").getD "") == "1"
  if !disableSharedCache then
    IO.FS.createDirAll sharedLeanCacheDir

  let pinsPairs ← Toolchain.checkPins Toolchain.toolchainPins "toolchain"
  let pinsJson := Lean.Json.mkObj (pinsPairs.toList.map fun (k, v) => (k, Lean.Json.str v))

  let linkClosure : Array String :=
    if st.rootMod.isSome then computeClosure st rootModuleName else #[]

  let mut rowMap : Std.HashMap String Lean.Json := {}
  let mut proofOnlyNames : Array String := #[]
  -- An intermediary's .olean can stay byte-identical when an imported
  -- implementation changes. Its transitive IR/borrow conventions still affect
  -- generated consumers. Propagate compilation identities through the DAG;
  -- direct .olean hashes alone can reuse C with a stale ownership convention.
  let mut dependencyBuildKeys : Std.HashMap String String := {}

  for wave in waves do
    let mut misses : Array PendingLeanJob := #[]
    for name in wave do
      let m ← match st.allModules.get? name with
        | some m => pure m
        | none => return .error (.toolError s!"validated wave references unknown module: {name}")
      let (root, rel) := moduleSourceLoc st m
      let src := root / rel
      let olean := st.oleanDir / (m.rel ++ ".olean")
      let ilean := st.oleanDir / (m.rel ++ ".ilean")
      let cfile := st.cDir / (name ++ ".c")

      let isUnreferencedLeaf :=
        if st.rootMod.isSome then !linkClosure.contains name
        else !(st.order.any fun other => (st.deps.getD other #[]).contains name)
      let srcText ← IO.FS.readFile src
      let splitModule := ((stripLeanComments srcText).splitOn "\n").any (fun line => strTrim line == "module")
      let proofOnly := (m.kind == "lean") && isUnreferencedLeaf && isProofOnlyLeanText srcText
      if proofOnly then
        proofOnlyNames := proofOnlyNames.push name

      let mut depPairs : Array (String × Lean.Json) := #[]
      let mut depBuildPairs : Array (String × Lean.Json) := #[]
      for d in st.deps.getD name #[] do
        match st.allModules.get? d with
        | none =>
          -- Authorized external/base dependencies are covered by `runtime_base_sha256`.
          if st.base.contains d then
            continue
          else
            return .error (.toolError s!"missing dependency module metadata: {name} imports {d}")
        | some dm =>
          let dh ← Ffi.sha256File (st.oleanDir / (dm.rel ++ ".olean")).toString
          depPairs := depPairs.push (d, .str dh)
          match dependencyBuildKeys.get? d with
          | some key => depBuildPairs := depBuildPairs.push (d, .str key)
          | none => return .error (.toolError s!"missing dependency compilation identity: {name} imports {d}")

      let srcSha ← Ffi.sha256File src.toString
      let stamp := Lean.Json.mkObj [
        ("schema", .str "lakeport-lean-stamp/3"),
        ("runtime_base_sha256", .str baseHash),
        ("source_sha256", .str srcSha),
        ("deps", Lean.Json.mkObj depPairs.toList),
        ("dependency_build_keys", Lean.Json.mkObj depBuildPairs.toList),
        ("pins", pinsJson),
        ("root", .str root.toString),
        ("rel", .str rel),
        ("proof_only", .bool proofOnly)
      ]
      let sharedKeyPayload := Lean.Json.mkObj [
        ("schema", .str "lakeport-lean-cache/3"),
        ("runtime_base_sha256", .str baseHash),
        ("source_sha256", .str srcSha),
        ("deps", Lean.Json.mkObj depPairs.toList),
        ("dependency_build_keys", Lean.Json.mkObj depBuildPairs.toList),
        ("pins", pinsJson),
        ("rel", .str rel),
        ("proof_only", .bool proofOnly)
      ]
      let cacheKey := Ffi.sha256Str sharedKeyPayload.compress
      dependencyBuildKeys := dependencyBuildKeys.insert name cacheKey
      let sp := stampsDir / (name ++ ".json")

      let cReady ← if proofOnly then pure true else cfile.pathExists
      let isLocalCached ←
        if (← sp.pathExists) && (← completeLeanModule olean splitModule) && (← ilean.pathExists) && cReady then
          try
            let prev ← Toolchain.loadJson sp
            pure (prev == stamp)
          catch _ => pure false
        else
          pure false

      if isLocalCached then
        if proofOnly && (← cfile.pathExists) then IO.FS.removeFile cfile
        let oh ← Ffi.sha256File olean.toString
        let ch ← if proofOnly then pure "" else Ffi.sha256File cfile.toString
        let cSz ← if proofOnly then pure 0 else pure (← IO.FS.readBinFile cfile).size
        rowMap := rowMap.insert name (Lean.Json.mkObj [
          ("cached", .bool true),
          ("proof_only", .bool proofOnly),
          ("c_bytes", .num cSz),
          ("olean_sha256", .str oh),
          ("c_sha256", .str ch)
        ])
        continue

      -- Check cross-target / cross-project content-addressed .olean/.ilean/.c cache
      let sharedOlean := sharedLeanCacheDir / (cacheKey ++ ".olean")
      let sharedIlean := sharedLeanCacheDir / (cacheKey ++ ".ilean")
      let sharedC     := sharedLeanCacheDir / (cacheKey ++ ".c")
      let sharedHit ←
        if disableSharedCache then pure false
        else if !(← completeLeanModule sharedOlean splitModule) || !(← sharedIlean.pathExists) then pure false
        else if proofOnly then pure true
        else sharedC.pathExists

      if sharedHit then
        if let some par := olean.parent then IO.FS.createDirAll par
        Toolchain.copyFileVerified sharedOlean olean
        for (src, dst) in (leanCompanions sharedOlean splitModule).zip (leanCompanions olean splitModule) do
          Toolchain.copyFileVerified src dst
        if ← sharedIlean.pathExists then Toolchain.copyFileVerified sharedIlean ilean
        if proofOnly then
          if ← cfile.pathExists then IO.FS.removeFile cfile
        else
          Toolchain.copyFileVerified sharedC cfile
        Toolchain.saveJson sp stamp
        let oh ← Ffi.sha256File olean.toString
        let ch ← if proofOnly then pure "" else Ffi.sha256File cfile.toString
        let cSz ← if proofOnly then pure 0 else pure (← IO.FS.readBinFile cfile).size
        rowMap := rowMap.insert name (Lean.Json.mkObj [
          ("cached", .bool true),
          ("shared_cache", .bool true),
          ("proof_only", .bool proofOnly),
          ("c_bytes", .num cSz),
          ("olean_sha256", .str oh),
          ("c_sha256", .str ch)
        ])
        continue

      if let some par := olean.parent then IO.FS.createDirAll par
      for f in #[olean, ilean, cfile] ++ leanCompanions olean splitModule do
        if ← f.pathExists then IO.FS.removeFile f
      misses := misses.push {
        name, mod := m, root, rel, olean, ilean, cfile, sp, stamp, cacheKey, proofOnly, splitModule
      }

    -- Compile cache misses in this validated topological wave in bounded parallel batches.
    -- Exact `chunkArray` and `resolveWorkerBudget` functions are kernel-proved to keep
    -- every batch size in `1..workerBudget.workers` (<= `defaultWorkerBudgetPolicy.hardMax`).
    for batch in LeanScheduler.chunkArray misses workerBudget.workers do
      let mut tasks : Array (PendingLeanJob × Task (Except IO.Error Toolchain.RunLeanResult)) := #[]
      for job in batch do
        let args :=
          if job.proofOnly then
            #["--json", "--root=" ++ job.root.toString, "-o", job.olean.toString, "-i", job.ilean.toString, job.rel]
          else
            #["--json", "--root=" ++ job.root.toString, "-o", job.olean.toString, "-i", job.ilean.toString, "-c", job.cfile.toString, job.rel]
        let logFile := st.buildDir / "logs" / s!"lean-{job.name}.log"
        let oleanDirs := #[st.oleanDir]
        let t ← IO.asTask (prio := .dedicated) do
          Toolchain.runLeanUnlocked args oleanDirs job.root (some logFile)
        tasks := tasks.push (job, t)

      for (job, t) in tasks do
        let runRes ← match ← IO.wait t with
          | .ok r => pure r
          | .error ioErr => return .error (.toolError s!"lean worker ({job.name}): {ioErr}")

        for line in runRes.output.splitOn "\n" do
          let trimmed := strTrimStart line
          if trimmed.startsWith "{" then
            if let .ok msgJson := Lean.Json.parse trimmed then
              if let some d ← mapLeanDiag st job.mod msgJson then
                if d.severity == "error" then
                  st := { st with diags := st.diags.push d }

        if runRes.exitCode != 0 then
          if !st.diags.any (·.severity == "error") then
            let disp ← relDisplay job.mod.source
            let tail := if runRes.output.length > 2000 then strDrop runRes.output (runRes.output.length - 2000) else runRes.output
            st := pushErr st disp 1 1 s!"lean exited {runRes.exitCode}: {tail}" "lean"
          if ← job.sp.pathExists then IO.FS.removeFile job.sp
          return .error (.buildFailed st.diags s!"lean ({job.name})")

        let oh ← Ffi.sha256File job.olean.toString
        let (ch, cSz, sorryCnt, initCnt) ←
          if job.proofOnly then
            let sCnt := countSubstrStr runRes.output "'sorry'"
            pure ("", 0, sCnt, 0)
          else
            let cbytes ← IO.FS.readBinFile job.cfile
            let ctext ← IO.FS.readFile job.cfile
            pure (Ffi.sha256Bytes cbytes, cbytes.size, countSubstrStr ctext "sorryAx", countInitLeanOrLakeCalls ctext)

        if !disableSharedCache then
          let pid ← Ffi.nowMs
          for (src, dst) in (leanCompanions job.olean job.splitModule).zip
              (leanCompanions (sharedLeanCacheDir / (job.cacheKey ++ ".olean")) job.splitModule) do
            let tmp := System.FilePath.mk (dst.toString ++ s!".{pid}.tmp")
            Toolchain.copyFileVerified src tmp
            IO.FS.rename tmp dst
          let tmpO := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.olean.tmp"
          Toolchain.copyFileVerified job.olean tmpO
          IO.FS.rename tmpO (sharedLeanCacheDir / (job.cacheKey ++ ".olean"))
          if ← job.ilean.pathExists then
            let tmpI := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.ilean.tmp"
            Toolchain.copyFileVerified job.ilean tmpI
            IO.FS.rename tmpI (sharedLeanCacheDir / (job.cacheKey ++ ".ilean"))
          if !job.proofOnly then
            let tmpC := sharedLeanCacheDir / s!"{job.cacheKey}.{pid}.c.tmp"
            Toolchain.copyFileVerified job.cfile tmpC
            IO.FS.rename tmpC (sharedLeanCacheDir / (job.cacheKey ++ ".c"))

        rowMap := rowMap.insert job.name (Lean.Json.mkObj [
          ("cached", .bool false),
          ("proof_only", .bool job.proofOnly),
          ("seconds", jsonFloat runRes.seconds),
          ("argv", .arr (runRes.argv.map Lean.Json.str)),
          ("olean_sha256", .str oh),
          ("c_sha256", .str ch),
          ("c_bytes", .num cSz),
          ("C_sorryAx", .num sorryCnt),
          ("C_initialize_Lean_or_Lake_calls", .num initCnt)
        ])
        Toolchain.saveJson job.sp job.stamp
        let padName := job.name ++ String.ofList (List.replicate (if job.name.length < 32 then 32 - job.name.length else 1) ' ')
        let tag := if job.proofOnly then " [proof-only, 0 B C]" else ""
        logLine st s!"  lean {padName} {runRes.seconds}s{tag}"

  let mut rows : Array (String × Lean.Json) := #[]
  for name in st.order do
    if let some rj := rowMap.get? name then
      rows := rows.push (name, rj)

  let t1 ← Ffi.nowMs
  let secs := Float.ofNat (t1 - t0).toNat / 1000.0
  if (← Toolchain.walkTree oleanBase) != baseInputs then
    return .error (.toolError "runtime base changed during Lean compilation")
  let pinsAfterPairs ← Toolchain.checkPins Toolchain.toolchainPins "toolchain"
  if pinsPairs != pinsAfterPairs then
    return .error (.toolError "toolchain pins changed during Lean compilation")
  let leanPhase := Lean.Json.mkObj [
    ("pruned_obsolete_artifacts", .arr (removedArtifacts.map Lean.Json.str)),
    ("runtime_base_sha256", .str baseHash),
    ("modules", Lean.Json.mkObj rows.toList),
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

def runCheckPipeline (st0 : PipelineState) : IO (Except CliError PipelineState) := do
  let t0 ← Ffi.nowMs
  let st1 ← match ← stepDiscover st0 with | .ok s => pure s | .error e => return .error e
  let st2 ← match ← stepLoadGlobals st1 with | .ok s => pure s | .error e => return .error e
  let st3 ← match ← stepLower st2 with | .ok s => pure s | .error e => return .error e
  let st4 ← match ← stepBundle st3 with | .ok s => pure s | .error e => return .error e
  let st5 ← match ← stepRootModule st4 with | .ok s => pure s | .error e => return .error e
  let st6 ← match ← stepGraph st5 with | .ok s => pure s | .error e => return .error e
  let tl0 ← Ffi.nowMs
  let st7 ← match ← stepCompileLean st6 with | .ok s => pure s | .error e => return .error e
  let tl1 ← Ffi.nowMs
  st7.pipeline.recordPhase "lean" (tl1 - tl0).toNat s!"{st7.order.size} module(s)"
  let t1 ← Ffi.nowMs
  let secs := Float.ofNat (t1 - t0).toNat / 1000.0
  return .ok (setPhase st7 "check_seconds" (jsonFloat secs))

/-- Run `lakeport check <project>` for `target`. -/
def checkProject (projectDir : System.FilePath) (target : String := "web")
    (precheck : Bool := true) (quiet : Bool := false) : IO (Except CliError BuildResult) := do
  let st0 ← match ← initPipeline projectDir target precheck false quiet with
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
