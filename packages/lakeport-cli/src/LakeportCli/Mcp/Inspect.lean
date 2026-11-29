import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.CssParser
import LakeportCli.LpCss
import LakeportCli.Project
import LakeportCli.Build
import LakeportCli.Reachability

/-!
# `LakeportCli.Mcp.Inspect` — Project, Route, Page, Diagnostic, Reachability & Proof Inventory Engine

Provides structured ground-truth inspection over Lakeport projects for both Tier-1
(`/_lakeport/mcp` in `lakeport dev`) and Tier-2 (`lakeport mcp` offline `lakeport_check`):
- `inspectProjectMetadata`
- `inspectRoutes`
- `inspectPageMetadata`
- `runCompilationIssues`
- `inspectProofInventory`
- `inspectReachability`
-/
namespace LakeportCli.Mcp.Inspect

private def containsSub (s sub : String) : Bool :=
  !sub.isEmpty && (s.splitOn sub).length > 1

private def fileBytesIfExists (p : System.FilePath) : IO Nat := do
  try
    if ← p.pathExists then
      let md ← p.metadata
      if md.type == .file then return md.byteSize.toNat
    return 0
  catch _ =>
    return 0

private def sha256IfExists (p : System.FilePath) : IO (Option String) := do
  try
    if ← p.pathExists then
      let md ← p.metadata
      if md.type == .file then return some (← Ffi.sha256File p.toString)
    return none
  catch _ =>
    return none

/-- Relative path from `root` when `target` is inside `root`, otherwise `target.toString`. -/
def relToRoot (root target : System.FilePath) : String :=
  let r := if root.toString.endsWith "/" then root.toString else root.toString ++ "/"
  let t := target.toString
  if t.startsWith r then strDrop t r.length else t

/-- Enrich a `Diag` with canonical `absFile`, `relFile`, and `origin` classification (`lp`, `lean`, `css`, `lakefile`). -/
def enrichDiagJson (projectRoot : System.FilePath) (d : Diag) : IO Lean.Json := do
  let rawFp := System.FilePath.mk d.file
  let candFp := if rawFp.isAbsolute then rawFp else (projectRoot / rawFp)
  let absFp ←
    if ← candFp.pathExists then Project.resolvePath candFp
    else if ← rawFp.pathExists then Project.resolvePath rawFp
    else pure candFp
  let rel := relToRoot projectRoot absFp
  let origin :=
    if d.file.endsWith ".lp" then "lp"
    else if d.file.endsWith ".lean" then "lean"
    else if d.file.endsWith ".css" || d.file.endsWith ".lpcss" then "css"
    else if d.file.endsWith "lakefile.toml" then "lakefile"
    else d.code
  let base : List (String × Lean.Json) := [
    ("file", .str d.file),
    ("relFile", .str rel),
    ("absFile", .str absFp.toString),
    ("line", .num d.line),
    ("col", .num d.col),
    ("severity", .str d.severity),
    ("code", .str d.code),
    ("origin", .str origin),
    ("message", .str d.message)
  ]
  let fields := match d.hint with
    | some h => if h.isEmpty then base else base ++ [("hint", .str h)]
    | none => base
  pure <| Lean.Json.mkObj fields

/-! ## Comment & String-Literal Sanitizer (Line/Column Preserving) -/

/-- Replace the contents of `--` line comments, nested `/- ... -/` block comments, and `"..."` string
    literals with ASCII spaces `' '`, preserving every `'\n'` at its exact byte/char index so 1-based
    `(line, col)` coordinates match the original source verbatim. -/
def maskCommentsAndStrings (src : String) : String := Id.run do
  let cs := src.toList.toArray
  let n := cs.size
  let mut out : Array Char := Array.mkEmpty n
  let mut i : Nat := 0
  while i < n do
    let c := cs[i]!
    -- `--` line comment
    if c == '-' && i + 1 < n && cs[i + 1]! == '-' then
      while i < n && cs[i]! != '\n' do
        out := out.push ' '
        i := i + 1
      continue
    -- Nested `/- ... -/` block comment
    if c == '/' && i + 1 < n && cs[i + 1]! == '-' then
      let mut depth : Nat := 1
      out := out.push ' '
      out := out.push ' '
      i := i + 2
      while i < n && depth > 0 do
        let ch := cs[i]!
        if ch == '/' && i + 1 < n && cs[i + 1]! == '-' then
          depth := depth + 1
          out := out.push ' '; out := out.push ' '
          i := i + 2
        else if ch == '-' && i + 1 < n && cs[i + 1]! == '/' then
          depth := depth - 1
          out := out.push ' '; out := out.push ' '
          i := i + 2
        else if ch == '\n' then
          out := out.push '\n'
          i := i + 1
        else
          out := out.push ' '
          i := i + 1
      continue
    -- `"..."` string literal
    if c == '"' then
      out := out.push '"'
      i := i + 1
      while i < n do
        let ch := cs[i]!
        if ch == '\\' && i + 1 < n then
          out := out.push ' '
          out := out.push (if cs[i + 1]! == '\n' then '\n' else ' ')
          i := i + 2
        else if ch == '"' then
          out := out.push '"'
          i := i + 1
          break
        else if ch == '\n' then
          out := out.push '\n'
          i := i + 1
        else
          out := out.push ' '
          i := i + 1
      continue
    -- Character literal `'x'` / `'\n'`
    if c == '\'' && i + 2 < n && (cs[i + 2]! == '\'' || (cs[i + 1]! == '\\' && i + 3 < n && cs[i + 3]! == '\'')) then
      let len := if cs[i + 1]! == '\\' then 4 else 3
      for _ in [0:len] do
        out := out.push ' '
      i := i + len
      continue
    out := out.push c
    i := i + 1
  return String.ofList out.toList

private def isIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '\'' || c == '!' || c == '?' || c == '.'

private def isWordChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '\''

/-- Find all whole-word occurrences of `tok` on a single masked line, returning 1-based column indices. -/
private def findWordColsOnLine (maskedLine : String) (tok : String) : Array Nat := Id.run do
  let cs := maskedLine.toList.toArray
  let tcs := tok.toList.toArray
  let n := cs.size
  let m := tcs.size
  if m == 0 || m > n then return #[]
  let mut cols : Array Nat := #[]
  let mut i : Nat := 0
  while i + m <= n do
    let mut eq := true
    for j in [0:m] do
      if cs[i + j]! != tcs[j]! then
        eq := false
    if eq then
      let prevOk := if i == 0 then true else !isWordChar cs[i - 1]!
      let nextOk := if i + m >= n then true else !isWordChar cs[i + m]!
      if prevOk && nextOk then
        cols := cols.push (i + 1)
        i := i + m
        continue
    i := i + 1
  return cols

/-- Discover all `.css` files in a package (`[lakeport].css` + `srcDir/**/*.css`). -/
private partial def collectPackageCssFiles (pkg : Package) : IO (Array (String × System.FilePath)) := do
  let mut out : Array (String × System.FilePath) := #[]
  if let some cssRel := pkg.lakeport.css then
    if !cssRel.isEmpty then
      let gp := pkg.root / cssRel
      if ← gp.pathExists then
        out := out.push ("global", gp)
  let rec walk (d : System.FilePath) (acc : Array (String × System.FilePath)) :
      IO (Array (String × System.FilePath)) := do
    if !(← d.pathExists) then return acc
    let mut cur := acc
    for e in (← d.readDir) do
      let fn := e.fileName
      if Project.excludedDirs.contains fn then continue
      if ← e.path.isDir then
        cur ← walk e.path cur
      else if fn.endsWith ".css" then
        if !cur.any (fun (_, p) => p.toString == e.path.toString) then
          cur := cur.push ("local", e.path)
    return cur
  walk pkg.srcDir out

/-! ## 1. `inspectProjectMetadata` (`get_project_metadata`) -/

def inspectProjectMetadata (projectDir : System.FilePath) (devServerInfo : Option Lean.Json := none) :
    IO (Except String Lean.Json) := do
  let absRoot ← Project.resolvePath projectDir
  let app ← match ← Project.loadPackage absRoot with
    | .ok p => pure p
    | .error e => return .error e.toString
  let pkgs := Project.allPackages app
  let mods ← match ← Project.discoverModules app "web" with
    | .ok ms => pure ms
    | .error e => return .error e.toString

  let mut lpRows : Array Lean.Json := #[]
  let mut leanRows : Array Lean.Json := #[]
  let mut sdkModCount : Nat := 0
  let mut appModCount : Nat := 0
  let mut depModCount : Nat := 0

  for m in mods do
    let pkgOpt := pkgs.find? (fun p => p.root.toString == m.pkgRoot.toString)
    let isSdk := pkgOpt.map (·.isSdk) |>.getD false
    if isSdk then
      sdkModCount := sdkModCount + 1
    else
      if m.pkgRoot.toString == app.root.toString then appModCount := appModCount + 1
      else depModCount := depModCount + 1
      let row := Lean.Json.mkObj ([
        ("module", .str m.name),
        ("package", .str m.pkgName),
        ("kind", .str m.kind),
        ("file", .str m.source.toString),
        ("relFile", .str (relToRoot absRoot m.source))
      ] ++ (if m.kind == "lp" then
        [("variants", .arr (m.variants.map fun (vt, vp) =>
          Lean.Json.mkObj [("target", .str vt), ("file", .str vp.toString)]))]
      else []))
      if m.kind == "lp" then lpRows := lpRows.push row
      else leanRows := leanRows.push row

  let mut cssRows : Array Lean.Json := #[]
  for pkg in pkgs do
    if pkg.isSdk then continue
    let cfiles ← collectPackageCssFiles pkg
    for (ckind, cp) in cfiles do
      let sz ← fileBytesIfExists cp
      cssRows := cssRows.push <| Lean.Json.mkObj [
        ("package", .str pkg.name),
        ("kind", .str ckind),
        ("file", .str cp.toString),
        ("relFile", .str (relToRoot absRoot cp)),
        ("bytes", .num sz)
      ]

  let distWeb := app.root / app.lakeport.outDir / "web"
  let wasmFp := distWeb / "wasm/app_lp2.wasm"
  let wasmGzFp := distWeb / "wasm/app_lp2.wasm.gz"
  let jsFp := distWeb / "wasm/app_lp2.js"
  let jsGzFp := distWeb / "wasm/app_lp2.js.gz"
  let cssFp := distWeb / "bundle.css"
  let cssGzFp := distWeb / "bundle.css.gz"
  let htmlFp := distWeb / "index.html"
  let lpcssBuildFp := app.root / ".lakeport/build/web/css/bundle.lpcss"
  let apkFp := app.root / app.lakeport.outDir / "android" / s!"{app.name}.apk"
  let linuxFp := app.root / app.lakeport.outDir / "linux" / app.name
  let winFp := app.root / app.lakeport.outDir / "windows" / s!"{app.name}.exe"

  let wasmBytes ← fileBytesIfExists wasmFp
  let wasmGzBytes ← fileBytesIfExists wasmGzFp
  let wasmSha ← sha256IfExists wasmFp
  let jsBytes ← fileBytesIfExists jsFp
  let jsGzBytes ← fileBytesIfExists jsGzFp
  let cssBytes ← fileBytesIfExists cssFp
  let cssGzBytes ← fileBytesIfExists cssGzFp
  let htmlBytes ← fileBytesIfExists htmlFp
  let lpcssBytes ← fileBytesIfExists lpcssBuildFp
  let lpcssSha ← sha256IfExists lpcssBuildFp
  let apkBytes ← fileBytesIfExists apkFp
  let linuxBytes ← fileBytesIfExists linuxFp
  let winBytes ← fileBytesIfExists winFp

  let lk := app.lakeport
  let cfgVer := (app.configJson.getObjValAs? String "version").toOption.getD "0.1.0"
  let cfgDesc := (app.configJson.getObjValAs? String "description").toOption
  let cfgLic := (app.configJson.getObjValAs? String "license").toOption

  let pkgSummaries := pkgs.map fun p =>
    Lean.Json.mkObj [
      ("name", .str p.name),
      ("root", .str p.root.toString),
      ("srcDir", .str p.srcDir.toString),
      ("sdk", .bool p.isSdk),
      ("libs", .arr (p.libs.map .str))
    ]

  return .ok <| Lean.Json.mkObj [
    ("projectRoot", .str app.root.toString),
    ("projectName", .str app.name),
    ("lakefile", Lean.Json.mkObj [
      ("path", .str (app.root / "lakefile.toml").toString),
      ("name", .str app.name),
      ("version", .str cfgVer),
      ("description", match cfgDesc with | some s => .str s | none => .null),
      ("license", match cfgLic with | some s => .str s | none => .null),
      ("libs", .arr (app.libs.map .str)),
      ("entry", match lk.entry with | some s => .str s | none => .null),
      ("app", match lk.app with | some s => .str s | none => .null),
      ("css", match lk.css with | some s => .str s | none => .null),
      ("bundleId", .str lk.bundleId),
      ("outDir", .str lk.outDir),
      ("hostEpoch", .arr (lk.hostEpoch.map Lean.toJson)),
      ("nodeCapacity", .num lk.nodeCapacity),
      ("web", Lean.Json.mkObj [
        ("mode", .str lk.web.mode),
        ("title", match lk.web.title with | some s => .str s | none => .null),
        ("themeColor", .str lk.web.themeColor),
        ("ssgRoutes", .arr (lk.web.ssgRoutes.map .str)),
        ("staticOnlyRoutes", .arr (lk.web.staticOnlyRoutes.map .str)),
        ("effectiveSsgRoutes", .arr ((Project.effectiveSsgRoutes lk.web).map .str)),
        ("caps", Lean.Json.mkObj [
          ("publicCap", .num lk.web.caps.publicCap),
          ("heldCap", .num lk.web.caps.heldCap)
        ])
      ])
    ]),
    ("configuredTargets", .arr (Project.allBuildTargets.map .str)),
    ("devServer", devServerInfo.getD .null),
    ("packages", .arr pkgSummaries),
    ("moduleInventory", Lean.Json.mkObj [
      ("counts", Lean.Json.mkObj [
        ("appModules", .num appModCount),
        ("dependencyModules", .num depModCount),
        ("sdkModules", .num sdkModCount),
        ("lpModules", .num lpRows.size),
        ("leanModules", .num leanRows.size),
        ("cssFiles", .num cssRows.size)
      ]),
      ("lpModules", .arr lpRows),
      ("leanModules", .arr leanRows),
      ("cssFiles", .arr cssRows)
    ]),
    ("artifacts", Lean.Json.mkObj [
      ("distWebDir", .str distWeb.toString),
      ("wasmBytes", .num wasmBytes),
      ("wasmGzipBytes", .num wasmGzBytes),
      ("wasmSha256", match wasmSha with | some h => .str h | none => .null),
      ("jsGlueBytes", .num jsBytes),
      ("jsGlueGzipBytes", .num jsGzBytes),
      ("bundleCssBytes", .num cssBytes),
      ("bundleCssGzipBytes", .num cssGzBytes),
      ("bundleLpcssBytes", .num lpcssBytes),
      ("bundleLpcssSha256", match lpcssSha with | some h => .str h | none => .null),
      ("indexHtmlBytes", .num htmlBytes),
      ("androidApkBytes", .num apkBytes),
      ("linuxBinBytes", .num linuxBytes),
      ("windowsExeBytes", .num winBytes)
    ]),
    ("toolchain", Lean.Json.mkObj [
      ("leanVersion", .str "4.35.0"),
      ("leanToolchainDir", .str Toolchain.leanTcDir.toString),
      ("emsdkDir", .str Toolchain.emsdkDir.toString),
      ("wasmTargetTriple", .str Toolchain.wasmTargetTriple),
      ("glueAbi", .num 5),
      ("wireSchema", .num 3),
      ("lp2GlueAbi", .num 5),
      ("wire2Schema", .num 3),
      ("elementSchema", .num 3),
      ("lpcssVersion", .num 1)
    ])
  ]

/-! ## 2. `inspectRoutes` (`get_routes`) -/

/-- Extract segment literal strings from a `["board", "task", encodeNatSeg id]` RHS expression. -/
private def extractRoutePatternFromRhs (rhs : String) : Option String := Id.run do
  let parts := rhs.splitOn "["
  if parts.length < 2 then return none
  let inside := strTakeWhile parts[1]! (· != ']')
  if inside.isEmpty && !containsSub rhs "[]" then return none
  if strTrim inside == "" then return some "/"
  let items := (inside.splitOn ",").map strTrim
  let mut segs : Array String := #[]
  for item in items do
    if item.startsWith "\"" && item.endsWith "\"" && item.length >= 2 then
      segs := segs.push (strTake (strDrop item 1) (item.length - 2))
    else if !item.isEmpty then
      -- Parameterized segment such as `encodeNatSeg id`
      let toks := (item.splitOn " ").filter (!·.isEmpty)
      let pName := toks.getLast?.getD "param"
      let cleanParam := String.ofList (pName.toList.filter fun c => c.isAlphanum || c == '_')
      segs := segs.push (":" ++ (if cleanParam.isEmpty then "param" else cleanParam))
  return some ("/" ++ "/".intercalate segs.toList)

def inspectRoutes (projectDir : System.FilePath) : IO (Except String Lean.Json) := do
  let absRoot ← Project.resolvePath projectDir
  let app ← match ← Project.loadPackage absRoot with
    | .ok p => pure p
    | .error e => return .error e.toString
  let pkgs := Project.allPackages app
  let mods ← match ← Project.discoverModules app "web" with
    | .ok ms => pure ms
    | .error e => return .error e.toString

  let mut routerModules : Array String := #[]
  let mut routeInductives : Array Lean.Json := #[]
  let mut codecs : Array Lean.Json := #[]
  let mut lawfulProofs : Array Lean.Json := #[]
  let mut presentations : Array Lean.Json := #[]

  for m in mods do
    let pkgOpt := pkgs.find? (fun p => p.root.toString == m.pkgRoot.toString)
    if pkgOpt.map (·.isSdk) |>.getD false then continue
    let raw ← try IO.FS.readFile m.source catch _ => pure ""
    if raw.isEmpty then continue
    let masked := maskCommentsAndStrings raw
    let rawLines := (raw.splitOn "\n").toArray
    let maskedLines := (masked.splitOn "\n").toArray
    let relFile := relToRoot absRoot m.source

    let usesRouter := containsSub masked "LakeportRouter" || containsSub masked "UrlCodec" ||
                      containsSub masked "RouterState" || containsSub masked "LawfulUrlCodec"
    if usesRouter then
      routerModules := routerModules.push m.name

    let nLines := maskedLines.size
    let mut idx : Nat := 0
    while idx < nLines do
      let ml := maskedLines[idx]!
      let rl := rawLines[idx]?.getD ml
      let trimmedM := strTrimStart ml
      let trimmedR := strTrim rl
      let lineNo := idx + 1

      -- Scan route inductive declarations (`inductive ...Route... where`)
      if trimmedM.startsWith "inductive " then
        let rest := strTrimStart (strDrop trimmedM 10)
        let typeName := strTakeWhile rest isWordChar
        if usesRouter || containsSub typeName "Route" || containsSub typeName "Page" || containsSub typeName "Tab" then
          let mut ctors : Array Lean.Json := #[]
          let mut j := idx + 1
          while j < nLines do
            let cl := strTrimStart maskedLines[j]!
            let cr := strTrim (rawLines[j]?.getD "")
            if cl.isEmpty then
              j := j + 1
              continue
            if cl.startsWith "| " || cl == "|" then
              let afterBar := strTrim (strDrop cr 1)
              let ctorName := strTakeWhile afterBar isWordChar
              let ctorParams := strTrim (strDrop afterBar ctorName.length)
              if !ctorName.isEmpty then
                ctors := ctors.push <| Lean.Json.mkObj [
                  ("name", .str ctorName),
                  ("params", .str ctorParams),
                  ("line", Lean.toJson (j + 1))
                ]
              j := j + 1
            else if cl.startsWith "deriving" then
              j := j + 1
              break
            else
              break
          if !ctors.isEmpty then
            routeInductives := routeInductives.push <| Lean.Json.mkObj [
              ("typeName", .str typeName),
              ("module", .str m.name),
              ("file", .str m.source.toString),
              ("relFile", .str relFile),
              ("line", .num lineNo),
              ("constructors", .arr ctors)
            ]

      -- Scan `UrlCodec` definitions and extract `toSegments` patterns
      if (trimmedM.startsWith "def " || trimmedM.startsWith "abbrev ") && containsSub ml "UrlCodec" then
        let afterKw := strTrimStart (strDrop trimmedM (if trimmedM.startsWith "def " then 4 else 7))
        let codecName := strTakeWhile afterKw isWordChar
        let mut segmentMappings : Array Lean.Json := #[]
        let mut j := idx + 1
        let mut inToSegments := false
        while j < nLines && j < idx + 60 do
          let cl := strTrim maskedLines[j]!
          let cr := strTrim (rawLines[j]?.getD "")
          if cl.startsWith "toSegments" then
            inToSegments := true
          else if cl.startsWith "ofSegments" then
            inToSegments := false
          else if !cl.isEmpty && !(maskedLines[j]!.startsWith " ") && !(maskedLines[j]!.startsWith "\t") then
            break
          else if inToSegments && cr.startsWith "|" && containsSub cr "=>" then
            let arrowParts := cr.splitOn "=>"
            let lhs := strTrim (strDrop arrowParts[0]! 1)
            let rhs := strTrim ("=>".intercalate (arrowParts.drop 1))
            let patOpt := extractRoutePatternFromRhs rhs
            segmentMappings := segmentMappings.push <| Lean.Json.mkObj [
              ("constructorPattern", .str lhs),
              ("pathTemplate", match patOpt with | some p => .str p | none => .null),
              ("segmentsExpr", .str rhs),
              ("line", Lean.toJson (j + 1))
            ]
          j := j + 1
        codecs := codecs.push <| Lean.Json.mkObj [
          ("name", .str codecName),
          ("module", .str m.name),
          ("file", .str m.source.toString),
          ("relFile", .str relFile),
          ("line", .num lineNo),
          ("signature", .str trimmedR),
          ("routes", .arr segmentMappings)
        ]

      -- Scan `LawfulUrlCodec` instances & route round-trip / SSG theorems
      if containsSub ml "LawfulUrlCodec" ||
         (trimmedM.startsWith "theorem " &&
          (containsSub ml "parseAppUrl" || containsSub ml "formatPath" || containsSub ml "roundTrip" || containsSub ml "routeCodec")) then
        lawfulProofs := lawfulProofs.push <| Lean.Json.mkObj [
          ("module", .str m.name),
          ("file", .str m.source.toString),
          ("relFile", .str relFile),
          ("line", .num lineNo),
          ("declaration", .str trimmedR)
        ]

      -- Scan `Presentation` classifiers (`.tab`, `.push`, `.sheet`)
      if (trimmedM.startsWith "def " && containsSub ml "Presentation") then
        presentations := presentations.push <| Lean.Json.mkObj [
          ("module", .str m.name),
          ("file", .str m.source.toString),
          ("relFile", .str relFile),
          ("line", .num lineNo),
          ("declaration", .str trimmedR)
        ]

      idx := idx + 1

  let webCfg := app.lakeport.web
  let effSsg := Project.effectiveSsgRoutes webCfg
  let ssgManifestFp := app.root / app.lakeport.outDir / "web/ssg-manifest.json"
  let ssgManifestJson ←
    if ← ssgManifestFp.pathExists then
      try Toolchain.loadJson ssgManifestFp catch _ => pure .null
    else
      pure .null

  return .ok <| Lean.Json.mkObj [
    ("projectRoot", .str app.root.toString),
    ("projectName", .str app.name),
    ("routerModules", .arr (routerModules.map .str)),
    ("routeDefinitions", .arr routeInductives),
    ("urlCodecs", .arr codecs),
    ("lawfulUrlCodecProofs", .arr lawfulProofs),
    ("presentationClassifiers", .arr presentations),
    ("webRoutingConfig", Lean.Json.mkObj [
      ("mode", .str webCfg.mode),
      ("ssgRoutes", .arr (webCfg.ssgRoutes.map .str)),
      ("staticOnlyRoutes", .arr (webCfg.staticOnlyRoutes.map .str)),
      ("effectiveSsgRoutes", .arr (effSsg.map .str))
    ]),
    ("prerenderedSsgManifest", ssgManifestJson)
  ]

/-! ## 3. `inspectPageMetadata` (`get_page_metadata`) -/

/-- Extract `descriptor := "..."` from an entry module if explicitly specified. -/
private def extractStyledAppDescriptor (src : String) : Option String := Id.run do
  let parts := src.splitOn "descriptor"
  if parts.length < 2 then return none
  for i in [1:parts.length] do
    let seg := strTrimStart parts[i]!
    if seg.startsWith ":=" then
      let rhs := strTrimStart (strDrop seg 2)
      if rhs.startsWith "\"" then
        let lit := strTakeWhile (strDrop rhs 1) (· != '"')
        return some lit
  return none

def inspectPageMetadata (projectDir : System.FilePath) (sessionMeta : Lean.Json := Lean.Json.mkObj []) :
    IO (Except String Lean.Json) := do
  let absRoot ← Project.resolvePath projectDir
  let app ← match ← Project.loadPackage absRoot with
    | .ok p => pure p
    | .error e => return .error e.toString
  let pkgs := Project.allPackages app
  let lk := app.lakeport
  let webCfg := lk.web

  let distWeb := app.root / lk.outDir / "web"
  let htmlFp := distWeb / "index.html"
  let htmlExists ← htmlFp.pathExists
  let htmlBytes ← fileBytesIfExists htmlFp
  let wasmFp := distWeb / "wasm/app_lp2.wasm"
  let wasmBytes ← fileBytesIfExists wasmFp
  let wasmSha ← sha256IfExists wasmFp
  let cssFp := distWeb / "bundle.css"
  let cssBytes ← fileBytesIfExists cssFp
  let cssSha ← sha256IfExists cssFp

  -- Inspect compiled `.lpcss` binary + global CSS class inventory
  let lpcssFp := app.root / ".lakeport/build/web/css/bundle.lpcss"
  let lpcssSummary : Lean.Json ←
    if ← lpcssFp.pathExists then
      let bsz ← fileBytesIfExists lpcssFp
      match ← LpCss.read lpcssFp with
      | .ok d =>
        pure <| Lean.Json.mkObj [
          ("exists", .bool true),
          ("version", .num d.version),
          ("flags", .num d.flags),
          ("byteLength", .num bsz),
          ("ruleCount", .num d.rules.size),
          ("keyframesCount", .num d.keyframes.size),
          ("stringCount", .num d.strings.size)
        ]
      | .error err =>
        pure (Lean.Json.mkObj [("exists", .bool true), ("error", .str err.toString)])
    else
      pure (Lean.Json.mkObj [("exists", .bool false), ("ruleCount", .num 0)])

  let mut globalClassNames : Array String := #[]
  for pkg in pkgs do
    if pkg.isSdk then continue
    if let some cssRel := pkg.lakeport.css then
      if !cssRel.isEmpty then
        let gp := pkg.root / cssRel
        if ← gp.pathExists then
          let raw ← try IO.FS.readFile gp catch _ => pure ""
          if let .ok sh := CssParser.parseGlobal raw gp.toString pkg.name then
            for (cls, _) in CssParser.globalClasses #[sh] do
              if !globalClassNames.contains cls then
                globalClassNames := globalClassNames.push cls

  -- Locate entry source to inspect `StyledApp` descriptor
  let mut descriptorOpt : Option String := none
  if let some entryMod := lk.entry then
    if let .ok mods ← Project.discoverModules app "web" then
      if let some em := mods.find? (fun m => m.name == entryMod) then
        let raw ← try IO.FS.readFile em.source catch _ => pure ""
        descriptorOpt := extractStyledAppDescriptor raw

  let epOwner := lk.hostEpoch[0]?.getD 42
  let epLife := lk.hostEpoch[1]?.getD 1
  let epReload := lk.hostEpoch[2]?.getD 1

  let buildManifestFp := app.root / ".lakeport/build/web/build-manifest.json"
  let ssgSummary : Lean.Json ←
    if ← buildManifestFp.pathExists then
      try
        let bm ← Toolchain.loadJson buildManifestFp
        pure ((bm.getObjVal? "ssg").toOption.getD .null)
      catch _ => pure .null
    else
      pure .null

  return .ok <| Lean.Json.mkObj [
    ("projectRoot", .str app.root.toString),
    ("projectName", .str app.name),
    ("session", sessionMeta),
    ("renderedSnapshot", Lean.Json.mkObj [
      ("distDir", .str distWeb.toString),
      ("mode", .str webCfg.mode),
      ("title", .str (webCfg.title.getD app.name)),
      ("description", match webCfg.description with | some d => .str d | none => .null),
      ("themeColor", .str webCfg.themeColor),
      ("indexHtmlExists", .bool htmlExists),
      ("indexHtmlBytes", .num htmlBytes),
      ("wasmBytes", .num wasmBytes),
      ("wasmSha256", match wasmSha with | some h => .str h | none => .null),
      ("bundleCssBytes", .num cssBytes),
      ("bundleCssSha256", match cssSha with | some h => .str h | none => .null),
      ("ssg", ssgSummary)
    ]),
    ("lpcss", Lean.Json.mkObj [
      ("path", .str lpcssFp.toString),
      ("bundle", lpcssSummary),
      ("globalDefinedClassCount", .num globalClassNames.size),
      ("sampleGlobalClasses", .arr ((globalClassNames.extract 0 (Nat.min 30 globalClassNames.size)).map .str))
    ]),
    ("styledApp", Lean.Json.mkObj [
      ("entryModule", match lk.entry with | some e => .str e | none => .null),
      ("appSymbol", match lk.app with | some a => .str a | none => .null),
      ("bundleId", .str lk.bundleId),
      ("descriptor", match descriptorOpt with | some d => .str d | none => .null),
      ("hostEpoch", Lean.Json.mkObj [
        ("owner", .num epOwner),
        ("lifetime", .num epLife),
        ("reload", .num epReload)
      ]),
      ("nodeCapacity", .num lk.nodeCapacity),
      ("caps", Lean.Json.mkObj [
        ("publicCap", .num webCfg.caps.publicCap),
        ("heldCap", .num webCfg.caps.heldCap)
      ]),
      ("session2DefaultProfile", Lean.Json.mkObj [
        ("inboundMaxFrames", .num 4),
        ("inboundMaxBytes", .num 512),
        ("outboundMaxFrames", .num 4),
        ("outboundMaxBytes", .num 512),
        ("fuel", .num 64)
      ]),
      ("commandAck", match webCfg.commandAck with
        | some ca => Lean.Json.mkObj [("messageId", .num ca.messageId), ("delayMs", .num ca.delayMs)]
        | none => .null)
    ])
  ]

/-! ## 4. `runCompilationIssues` (`get_compilation_issues`) -/

def runCompilationIssues (projectDir : System.FilePath) (target : String := "web")
    (precheck : Bool := true) : IO (Except String (Lean.Json × Array Diag × Bool × Option String)) := do
  if !Project.allBuildTargets.contains target then
    return .error s!"invalid target '{target}' (expected web|android|ios|macos|linux|windows)"
  let absRoot ← Project.resolvePath projectDir
  let t0 ← Ffi.nowMs
  let res ← Build.checkProject absRoot target precheck true false
  let t1 ← Ffi.nowMs
  let elapsedMs := (t1 - t0).toNat
  match res with
  | .ok br =>
    let mut diagJsons : Array Lean.Json := #[]
    for d in br.diags do
      diagJsons := diagJsons.push (← enrichDiagJson absRoot d)
    let errCnt := (br.diags.filter (·.severity == "error")).size
    let warnCnt := (br.diags.filter (·.severity != "error")).size
    let payload := Lean.Json.mkObj [
      ("ok", .bool true),
      ("projectRoot", .str absRoot.toString),
      ("projectName", .str br.app.name),
      ("target", .str target),
      ("precheck", .bool precheck),
      ("elapsedMs", .num elapsedMs),
      ("moduleCount", .num br.order.size),
      ("modules", .arr (br.order.map .str)),
      ("errorCount", .num errCnt),
      ("warningCount", .num warnCnt),
      ("failedPhase", .null),
      ("diagnostics", .arr diagJsons)
    ]
    return .ok (payload, br.diags, true, none)
  | .error (.buildFailed diags phase) =>
    let mut diagJsons : Array Lean.Json := #[]
    for d in diags do
      diagJsons := diagJsons.push (← enrichDiagJson absRoot d)
    let errCnt := (diags.filter (·.severity == "error")).size
    let warnCnt := (diags.filter (·.severity != "error")).size
    let payload := Lean.Json.mkObj [
      ("ok", .bool false),
      ("projectRoot", .str absRoot.toString),
      ("target", .str target),
      ("precheck", .bool precheck),
      ("elapsedMs", .num elapsedMs),
      ("errorCount", .num errCnt),
      ("warningCount", .num warnCnt),
      ("failedPhase", .str phase),
      ("diagnostics", .arr diagJsons)
    ]
    return .ok (payload, diags, false, some phase)
  | .error e =>
    return .error e.toString

/-! ## 5. `inspectProofInventory` (`get_proof_inventory`) -/

private def topLevelDeclPrefixes : Array String := #[
  "theorem ", "lemma ", "def ", "abbrev ", "structure ", "inductive ", "class ",
  "instance ", "instance:", "axiom ", "opaque ", "private ", "protected ", "partial ",
  "unsafe ", "noncomputable ", "@[", "end ", "namespace "
]

private def isNewTopDecl (trimmedMasked : String) : Bool :=
  topLevelDeclPrefixes.any fun p => trimmedMasked.startsWith p

/-- Detect explicit `!` partial helpers (`panic!`, `unreachable!`, `.get!`, `.head!`, `.back!`, `[...]!`) on a masked line. -/
private def scanBangPatternsOnLine (maskedLine : String) : Array (String × Nat) := Id.run do
  let mut hits : Array (String × Nat) := #[]
  for kw in #["panic!", "unreachable!", "get!", "head!", "back!", "getLast!", "fromUTF8!"] do
    for col in findWordColsOnLine maskedLine kw do
      hits := hits.push (kw, col)
  -- Index syntax `xs[i]!` (exclude `!=` inequality)
  let cs := maskedLine.toList.toArray
  let n := cs.size
  for i in [0:n] do
    if i + 1 < n && cs[i]! == ']' && cs[i + 1]! == '!' then
      let isNeq := i + 2 < n && cs[i + 2]! == '='
      if !isNeq then
        hits := hits.push ("[...]!", i + 1)
  return hits

/-- Current binary validation; historical governance pins are excluded. -/
def checkStage3bPinStatus : IO Lean.Json := do
  let checkGroup (pins : Array (String × String)) (name : String) (allowRet : Bool) :
      IO (Bool × Nat × Array String) := do
    try
      let checked ← Toolchain.checkPins pins name allowRet
      pure (true, checked.size, #[])
    catch e =>
      pure (false, pins.size, #[e.toString])
  let (tcOk, tcCnt, tcErrs) ← checkGroup Toolchain.toolchainPins "toolchain" false
  let (wrOk, wrCnt, wrErrs) ← checkGroup Toolchain.webrtPins "web-runtime" false
  let (frOk, frCnt, frErrs) : Bool × Nat × Array String := (true, 0, #[]) -- Historical replay is verify-stage3b only.
  let allOk := tcOk && wrOk && frOk
  let allErrs := tcErrs ++ wrErrs ++ frErrs
  pure <| Lean.Json.mkObj [
    ("verified", .bool allOk),
    ("toolchainPinsOk", .bool tcOk),
    ("toolchainPinCount", .num tcCnt),
    ("webRuntimePinsOk", .bool wrOk),
    ("webRuntimePinCount", .num wrCnt),
    ("historicalStage3bReplay", .str "not-run; use verify-stage3b"),
    ("totalPinsChecked", Lean.toJson (tcCnt + wrCnt + frCnt)),
    ("mismatches", .arr (allErrs.map .str))
  ]

def inspectProofInventory (projectDir : System.FilePath) (target : String := "web")
    (includeSdk : Bool := false) : IO (Except String Lean.Json) := do
  let absRoot ← Project.resolvePath projectDir
  let app ← match ← Project.loadPackage absRoot with
    | .ok p => pure p
    | .error e => return .error e.toString
  let pkgs := Project.allPackages app
  let mods ← match ← Project.discoverModules app target with
    | .ok ms => pure ms
    | .error e => return .error e.toString

  let oleanDir := app.root / ".lakeport/build" / target / "olean"

  let mut projectTheorems : Array Lean.Json := #[]
  let mut sdkTheorems : Array Lean.Json := #[]
  let mut sdkTheoremCounts : Array (String × Lean.Json) := #[]
  let mut contractUsages : Array Lean.Json := #[]
  let mut sorryItems : Array Lean.Json := #[]
  let mut axiomItems : Array Lean.Json := #[]
  let mut unsafeItems : Array Lean.Json := #[]
  let mut partialItems : Array Lean.Json := #[]
  let mut bangItems : Array Lean.Json := #[]
  let mut ffiItems : Array Lean.Json := #[]
  let mut nativeDecideItems : Array Lean.Json := #[]
  let mut moduleStatuses : Array Lean.Json := #[]

  -- Pre-count per-SDK theorems
  let mut sdkCountMap : Std.HashMap String Nat := {}

  for m in mods do
    let pkgOpt := pkgs.find? (fun p => p.root.toString == m.pkgRoot.toString)
    let isSdk := pkgOpt.map (·.isSdk) |>.getD false
    let raw ← try IO.FS.readFile m.source catch _ => pure ""
    if raw.isEmpty then continue
    let masked := maskCommentsAndStrings raw
    let rawLines := (raw.splitOn "\n").toArray
    let maskedLines := (masked.splitOn "\n").toArray
    let nLines := maskedLines.size
    let relFile := relToRoot absRoot m.source

    -- Check `.olean` artifact freshness relative to source mtime
    let oleanFp := oleanDir / (m.rel ++ ".olean")
    let srcMtime ← Ffi.fileMtimeNs m.source.toString
    let oleanMtime ← Ffi.fileMtimeNs oleanFp.toString
    let oleanStatus :=
      if oleanMtime == 0 then "missing-olean"
      else if oleanMtime >= srcMtime && srcMtime != 0 then "checked-fresh"
      else "stale-needs-check"

    if !isSdk then
      moduleStatuses := moduleStatuses.push <| Lean.Json.mkObj [
        ("module", .str m.name),
        ("package", .str m.pkgName),
        ("kind", .str m.kind),
        ("relFile", .str relFile),
        ("oleanStatus", .str oleanStatus)
      ]

    let mut idx : Nat := 0
    while idx < nLines do
      let ml := maskedLines[idx]!
      let rl := rawLines[idx]?.getD ml
      let trimmedM := strTrimStart ml
      let trimmedR := strTrim rl
      let lineNo := idx + 1

      -- 1. `theorem` / `lemma` declarations
      let thmPfx : Option Nat :=
        if trimmedM.startsWith "theorem " then some 8
        else if trimmedM.startsWith "private theorem " then some 16
        else if trimmedM.startsWith "protected theorem " then some 18
        else if trimmedM.startsWith "@[simp] theorem " then some 16
        else if trimmedM.startsWith "lemma " then some 6
        else none

      if let some dropN := thmPfx then
        let afterKw := strTrimStart (strDrop trimmedM dropN)
        let thmName := strTakeWhile afterKw isIdentChar
        let col1 := (ml.length - trimmedM.length) + 1
        -- Scan theorem body up to next top-level declaration
        let mut bodyEnd := idx + 1
        let mut sigLines : Array String := #[trimmedR]
        let mut hasSorry := !(findWordColsOnLine ml "sorry").isEmpty
        let mut hasDecide := !(findWordColsOnLine ml "decide").isEmpty
        let mut hasNatDecide := !(findWordColsOnLine ml "native_decide").isEmpty
        while bodyEnd < nLines do
          let bml := maskedLines[bodyEnd]!
          let bTrim := strTrimStart bml
          if !bTrim.isEmpty && (bml.length == bTrim.length) && isNewTopDecl bTrim then
            break
          if sigLines.size < 3 && !containsSub (sigLines.back!) ":=" then
            sigLines := sigLines.push (strTrim (rawLines[bodyEnd]?.getD ""))
          if !(findWordColsOnLine bml "sorry").isEmpty then hasSorry := true
          if !(findWordColsOnLine bml "decide").isEmpty then hasDecide := true
          if !(findWordColsOnLine bml "native_decide").isEmpty then hasNatDecide := true
          bodyEnd := bodyEnd + 1

        let sigJoined := " ".intercalate (sigLines.toList.filter (!·.isEmpty))
        let sigClean := strTrim ((sigJoined.splitOn ":=").head?.getD sigJoined)
        let thmJson := Lean.Json.mkObj [
          ("name", .str thmName),
          ("module", .str m.name),
          ("package", .str m.pkgName),
          ("sdk", .bool isSdk),
          ("file", .str m.source.toString),
          ("relFile", .str relFile),
          ("line", .num lineNo),
          ("col", .num col1),
          ("signature", .str (strTake sigClean 240)),
          ("usesSorry", .bool hasSorry),
          ("usesDecide", .bool hasDecide),
          ("usesNativeDecide", .bool hasNatDecide),
          ("oleanStatus", .str oleanStatus)
        ]
        if isSdk then
          sdkCountMap := sdkCountMap.insert m.pkgName (sdkCountMap.getD m.pkgName 0 + 1)
          if includeSdk then
            sdkTheorems := sdkTheorems.push thmJson
        else
          projectTheorems := projectTheorems.push thmJson

      -- Project/local package trust & contract scan (skip SDK unless `includeSdk` is set)
      if !isSdk || includeSdk then
        -- 2. Formal contract & domain law primitives
        for (contractSym, category) in #[
          ("LawfulUrlCodec", "router-url-bijection"),
          ("UrlCodec", "router-codec"),
          ("MemoCell", "proved-view-memoization"),
          ("MemoKeyedList", "proved-keyed-list-memoization"),
          ("Outbox", "idempotent-outbox"),
          ("OutboxEntry", "idempotent-outbox"),
          ("DeliveryStatus", "unknown-outcome-delivery"),
          ("unknownOutcome", "unknown-outcome-reconciliation"),
          ("EffectReq", "typed-host-effect"),
          ("EffectResp", "typed-host-effect"),
          ("StyledApp", "lakeport-abi5-app-contract")
        ] do
          let cols := findWordColsOnLine ml contractSym
          if !cols.isEmpty && !trimmedM.startsWith "import " && !trimmedM.startsWith "open " then
            contractUsages := contractUsages.push <| Lean.Json.mkObj [
              ("symbol", .str contractSym),
              ("category", .str category),
              ("module", .str m.name),
              ("package", .str m.pkgName),
              ("file", .str m.source.toString),
              ("relFile", .str relFile),
              ("line", .num lineNo),
              ("col", .num cols[0]!),
              ("excerpt", .str (strTake trimmedR 180))
            ]

        -- 3. Distinct Trust & Totality Categories (`sorry`, `axiom`, `unsafe`, `partial`, `!`, `@[extern]`, `native_decide`)
        for col in findWordColsOnLine ml "sorry" do
          sorryItems := sorryItems.push <| Lean.Json.mkObj [
            ("module", .str m.name), ("file", .str m.source.toString), ("relFile", .str relFile),
            ("line", .num lineNo), ("col", .num col), ("excerpt", .str (strTake trimmedR 160))
          ]
        if trimmedM.startsWith "axiom " || trimmedM.startsWith "private axiom " then
          axiomItems := axiomItems.push <| Lean.Json.mkObj [
            ("module", .str m.name), ("file", .str m.source.toString), ("relFile", .str relFile),
            ("line", .num lineNo), ("col", .num 1), ("declaration", .str (strTake trimmedR 180))
          ]
        for col in findWordColsOnLine ml "unsafe" do
          unsafeItems := unsafeItems.push <| Lean.Json.mkObj [
            ("module", .str m.name), ("file", .str m.source.toString), ("relFile", .str relFile),
            ("line", .num lineNo), ("col", .num col), ("excerpt", .str (strTake trimmedR 160))
          ]
        for col in findWordColsOnLine ml "partial" do
          partialItems := partialItems.push <| Lean.Json.mkObj [
            ("module", .str m.name), ("file", .str m.source.toString), ("relFile", .str relFile),
            ("line", .num lineNo), ("col", .num col), ("excerpt", .str (strTake trimmedR 160))
          ]
        for (bpat, bcol) in scanBangPatternsOnLine ml do
          bangItems := bangItems.push <| Lean.Json.mkObj [
            ("pattern", .str bpat), ("module", .str m.name), ("file", .str m.source.toString),
            ("relFile", .str relFile), ("line", .num lineNo), ("col", .num bcol),
            ("excerpt", .str (strTake trimmedR 160))
          ]
        if containsSub ml "@[extern" || containsSub ml "@[implemented_by" then
          ffiItems := ffiItems.push <| Lean.Json.mkObj [
            ("module", .str m.name), ("file", .str m.source.toString), ("relFile", .str relFile),
            ("line", .num lineNo), ("excerpt", .str (strTake trimmedR 180))
          ]
        for col in findWordColsOnLine ml "native_decide" do
          nativeDecideItems := nativeDecideItems.push <| Lean.Json.mkObj [
            ("module", .str m.name), ("file", .str m.source.toString), ("relFile", .str relFile),
            ("line", .num lineNo), ("col", .num col), ("excerpt", .str (strTake trimmedR 160))
          ]

      idx := idx + 1

  for pkg in pkgs do
    if pkg.isSdk then
      let cnt := sdkCountMap.getD pkg.name 0
      sdkTheoremCounts := sdkTheoremCounts.push (pkg.name, .num cnt)

  let s3bJson ← checkStage3bPinStatus
  let freshCount := (moduleStatuses.filter fun j =>
    (j.getObjValAs? String "oleanStatus").toOption == some "checked-fresh").size
  let allModulesFresh := !moduleStatuses.isEmpty && freshCount == moduleStatuses.size
  let sorryFree := sorryItems.isEmpty && axiomItems.isEmpty

  return .ok <| Lean.Json.mkObj ([
    ("projectRoot", .str app.root.toString),
    ("projectName", .str app.name),
    ("target", .str target),
    ("summary", Lean.Json.mkObj [
      ("projectTheoremCount", .num projectTheorems.size),
      ("contractUsageCount", .num contractUsages.size),
      ("sorryCount", .num sorryItems.size),
      ("customAxiomCount", .num axiomItems.size),
      ("unsafeCount", .num unsafeItems.size),
      ("partialDeclCount", .num partialItems.size),
      ("bangPanicAccessorCount", .num bangItems.size),
      ("ffiBoundaryCount", .num ffiItems.size),
      ("nativeDecideCount", .num nativeDecideItems.size),
      ("sorryAndAxiomFree", .bool sorryFree),
      ("allProjectModulesOleanFresh", .bool allModulesFresh),
      ("freshModuleCount", .num freshCount),
      ("totalProjectModules", .num moduleStatuses.size),
      ("sdkTheoremsByPackage", Lean.Json.mkObj sdkTheoremCounts.toList)
    ]),
    ("theorems", .arr projectTheorems),
    ("domainLawsAndContracts", .arr contractUsages),
    ("trustAndTotalityAudit", Lean.Json.mkObj [
      ("sorryOccurrences", .arr sorryItems),
      ("customAxioms", .arr axiomItems),
      ("unsafeOccurrences", .arr unsafeItems),
      ("partialDeclarations", .arr partialItems),
      ("bangPanicAccessors", .arr bangItems),
      ("ffiBoundaries", .arr ffiItems),
      ("nativeDecideOccurrences", .arr nativeDecideItems)
    ]),
    ("moduleElaborationStatus", .arr moduleStatuses),
    ("stage3bVerification", s3bJson),
    ("assuranceScopeNote", .str
      "Kernel-checked theorems establish pure Lean model, URL bijection, memo coherence, and wire codec properties; runtime host conformance is separately gated by Stage 3b and target verification receipts (per docs/architecture.md).")
  ] ++ (if includeSdk then [("sdkTheorems", .arr sdkTheorems)] else []))

/-! ## 6. `inspectReachability` (`get_reachability`) -/

def inspectReachability (projectDir : System.FilePath) (opts : Reachability.ReachabilityOptions := {}) :
    IO (Except String Lean.Json) := do
  match ← Reachability.analyzeReachability projectDir opts with
  | .ok (payload, _) => return .ok payload
  | .error e => return .error e

end LakeportCli.Mcp.Inspect
