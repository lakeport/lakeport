import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Config

/-!
# `LakeportCli.Tailwind` — Turnkey Zero-Config Tailwind CSS v4.3.5 Pipeline

Auto-detects Tailwind CSS v4 usage (`@import "tailwindcss"` in CSS or `"tailwind": true` in
`lakeport.json`), scans `.lp` and `.lean` project sources for utility classes (including
`class="..."`, `className="..."`, dynamic Lean string literals, arbitrary values/variants,
and `@source` directives), invokes the pinned Tailwind CSS v4.3.5 engine (`@tailwindcss/cli`
or standalone `tailwindcss` binary) with content-addressed caching, and emits compiled CSS
that flows directly into `bundle.css` (Web) and `bundle.lpcss` (Android, iOS, macOS, Linux,
Windows) as well as millisecond CSS-only HMR updates in `lakeport dev`.
-/

namespace LakeportCli.Tailwind

structure TailwindDetection where
  enabled : Bool
  reason : String
  entryPath : Option System.FilePath := none
  synthesized : Bool := false
  deriving Repr, Inhabited

structure ResolvedTailwindBin where
  binPath : System.FilePath
  nodeModulesDir : Option System.FilePath := none
  version : String := "4.3.5"
  deriving Repr, Inhabited

structure TailwindCompileResult where
  css : String
  sourceMap : Option String := none
  classesScanned : Array String := #[]
  scannedFiles : Array System.FilePath := #[]
  cached : Bool := false
  elapsedMs : Nat := 0
  binaryPath : String := ""
  version : String := "4.3.5"
  warnings : Array String := #[]
  deriving Inhabited

def TailwindCompileResult.toJson (r : TailwindCompileResult) : Lean.Json :=
  Lean.Json.mkObj [
    ("enabled", .bool true),
    ("version", .str r.version),
    ("binary", .str r.binaryPath),
    ("cached", .bool r.cached),
    ("elapsed_ms", .num r.elapsedMs),
    ("classes_scanned", .num r.classesScanned.size),
    ("scanned_files", .num r.scannedFiles.size),
    ("warnings", .arr (r.warnings.map .str))
  ]

/-! ## 1. Auto-Detection -/

private def containsSub (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

/-- True iff `cssText` contains a Tailwind v4 import (`@import "tailwindcss"` or `@import 'tailwindcss'`). -/
def cssUsesTailwind (cssText : String) : Bool :=
  containsSub cssText "@import \"tailwindcss\"" ||
  containsSub cssText "@import 'tailwindcss'" ||
  containsSub cssText "@import \"tailwindcss/" ||
  containsSub cssText "@import 'tailwindcss/"

/-- Detect whether Tailwind CSS v4 should run for this project and resolve its entry stylesheet. -/
def detectTailwind (cfg : Config.ResolvedConfig) (pkgCssRel : Option String) : IO TailwindDetection := do
  let tw := cfg.css.tailwind
  if tw.enabled == some false then
    return { enabled := false, reason := "explicitly disabled in lakeport.json" }

  -- Determine candidate CSS entry files in priority order
  let mut explicitCandidates : Array System.FilePath := #[]
  if let some inp := tw.input then
    if !inp.isEmpty then explicitCandidates := explicitCandidates.push (cfg.root / inp)
  if let some entry := cfg.css.entry then
    if !entry.isEmpty && !explicitCandidates.any (·.toString == (cfg.root / entry).toString) then
      explicitCandidates := explicitCandidates.push (cfg.root / entry)
  if let some pcss := pkgCssRel then
    if !pcss.isEmpty && !explicitCandidates.any (·.toString == (cfg.root / pcss).toString) then
      explicitCandidates := explicitCandidates.push (cfg.root / pcss)

  let mut candidates := explicitCandidates
  -- Only probe conventional fallback filenames when no explicit CSS entry was set or tailwind was explicitly enabled
  if explicitCandidates.isEmpty || tw.enabled == some true then
    for fallback in #["src/tailwind.css", "src/app.css", "tailwind.css", "app.css"] do
      let fp := cfg.root / fallback
      if !candidates.any (fun c => c.toString == fp.toString) then
        candidates := candidates.push fp

  -- Check if any candidate CSS file imports Tailwind v4
  for cand in candidates do
    if (← cand.pathExists) && !(← cand.isDir) then
      let txt ← IO.FS.readFile cand
      if cssUsesTailwind txt then
        return {
          enabled := true
          reason := s!"auto-detected @import \"tailwindcss\" in {cand}"
          entryPath := some cand
          synthesized := false
        }

  -- If explicitly enabled in `lakeport.json` (`"tailwind": true`), use the first existing CSS entry or synthesize one
  if tw.enabled == some true then
    for cand in candidates do
      if (← cand.pathExists) && !(← cand.isDir) then
        return {
          enabled := true
          reason := "enabled via lakeport.json (tailwind: true)"
          entryPath := some cand
          synthesized := false
        }
    return {
      enabled := true
      reason := "enabled via lakeport.json (zero-config synthesized @import \"tailwindcss\")"
      entryPath := none
      synthesized := true
    }

  return { enabled := false, reason := "no @import \"tailwindcss\" detected" }

/-! ## 2. Pure-Lean `.lp` & `.lean` Class Scanner -/

private def isCandidateChar (c : Char) : Bool :=
  c.isAlphanum ||
  c == '-' || c == '_' || c == ':' || c == '/' || c == '.' ||
  c == '[' || c == ']' || c == '(' || c == ')' || c == '!' ||
  c == '@' || c == '#' || c == '%' || c == '=' || c == ',' ||
  c == '+' || c == '*' || c == '>' || c == '&' || c == '~' ||
  c == '\'' || c == '$'

/-- Heuristic filter for valid Tailwind v4 utility class candidates extracted from strings.
    Accepts utility tokens (`flex`, `p-4`, `bg-teal-500`, `dark:bg-stone-900`,
    `data-[active=true]:text-teal-700`, `ring-teal-600/20`, `-translate-x-2`, `w-[180px]`,
    `@md:grid-cols-2`, `!p-0`) while rejecting URLs, paths, punctuation-only fragments, and prose sentences. -/
def isLikelyTailwindToken (tok : String) : Bool := Id.run do
  if tok.isEmpty || tok.length > 128 then return false
  if tok.startsWith "http://" || tok.startsWith "https://" || tok.startsWith "/" || tok.startsWith "./" || tok.startsWith "../" then
    return false
  let cs := tok.toList
  let first := cs.head!
  let validStart :=
    first.isLower || first == '-' || first == '!' || first == '@' || first == '[' || first == '*'
  if !validStart then return false
  if !cs.all isCandidateChar then return false
  -- Must contain at least one ASCII letter
  if !cs.any (fun c => ('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z')) then return false
  -- Balanced square brackets if any
  let mut depth : Int := 0
  for c in cs do
    if c == '[' then depth := depth + 1
    else if c == ']' then
      depth := depth - 1
      if depth < 0 then return false
  if depth != 0 then return false
  return true

/-- Split a whitespace-delimited class string and push likely Tailwind tokens into `acc`. -/
private def collectTokensFromString (s : String) (acc : Array String) : Array String := Id.run do
  let mut out := acc
  let cs := s.toList.toArray
  let n := cs.size
  let mut i : Nat := 0
  while i < n do
    while i < n && (cs[i]! == ' ' || cs[i]! == '\t' || cs[i]! == '\r' || cs[i]! == '\n') do
      i := i + 1
    let start := i
    while i < n && !(cs[i]! == ' ' || cs[i]! == '\t' || cs[i]! == '\r' || cs[i]! == '\n') do
      i := i + 1
    if i > start then
      let tok := String.ofList (cs.extract start i).toList
      if isLikelyTailwindToken tok then
        out := out.push tok
  return out

/-- Extract candidate Tailwind CSS utility classes from `.lp` or `.lean` source text.
    Scans `class="..."`, `className="..."`, and Lean/TSX string literals while skipping comments. -/
def extractClassesFromSource (src : String) : Array String := Id.run do
  let cs := src.toList.toArray
  let n := cs.size
  let mut raw : Array String := #[]
  let mut i : Nat := 0
  let mut blockDepth : Nat := 0
  while i < n do
    let c := cs[i]!
    let nxt : Char := if i + 1 < n then cs[i + 1]! else '\x00'
    if blockDepth > 0 then
      if c == '/' && nxt == '-' then
        blockDepth := blockDepth + 1; i := i + 2
      else if c == '-' && nxt == '/' then
        blockDepth := blockDepth - 1; i := i + 2
      else
        i := i + 1
    else if c == '-' && nxt == '-' then
      while i < n && cs[i]! != '\n' do i := i + 1
    else if c == '/' && nxt == '-' then
      blockDepth := 1; i := i + 2
    else if c == '"' then
      -- Double-quoted string literal (`class="..."`, `className="..."`, or Lean `"..."`)
      i := i + 1
      let mut buf : Array Char := #[]
      while i < n && cs[i]! != '"' do
        if cs[i]! == '\\' && i + 1 < n then
          buf := buf.push cs[i + 1]!
          i := i + 2
        else
          buf := buf.push cs[i]!
          i := i + 1
      if i < n && cs[i]! == '"' then i := i + 1
      let s := String.ofList buf.toList
      raw := collectTokensFromString s raw
    else
      i := i + 1
  -- Deduplicate and sort deterministically
  let sorted := Toolchain.sortByteOrder raw
  let mut dedup : Array String := #[]
  for tok in sorted do
    if dedup.isEmpty || dedup.back! != tok then
      dedup := dedup.push tok
  return dedup

/-- Extract `@source "..."` paths declared inside a Tailwind v4 CSS file. -/
def extractSourceDirectives (cssText : String) : Array String := Id.run do
  let mut out : Array String := #[]
  for rawLine in cssText.splitOn "\n" do
    let line := strTrim rawLine
    if line.startsWith "@source " then
      let rest := strTrimStart (strDrop line 8)
      let quote? : Option Char :=
        if rest.startsWith "\"" then some '"'
        else if rest.startsWith "'" then some '\''
        else none
      if let some q := quote? then
        let after := strDrop rest 1
        match after.splitOn (toString q) with
        | pat :: _ =>
          if !pat.isEmpty && !out.contains pat then
            out := out.push pat
        | [] => pure ()
  return out

private partial def walkSourceFiles (dir : System.FilePath) (acc : Array System.FilePath) :
    IO (Array System.FilePath) := do
  if !(← dir.pathExists) || !(← dir.isDir) then return acc
  let mut cur := acc
  for e in (← dir.readDir) do
    let fn := e.fileName
    if fn == ".lakeport" || fn == "dist" || fn == ".git" || fn == ".lake" || fn == "node_modules" || fn == "tests" then
      continue
    if ← e.path.isDir then
      cur ← walkSourceFiles e.path cur
    else if fn.endsWith ".lp" || fn.endsWith ".lean" || fn.endsWith ".html" then
      cur := cur.push e.path
  return cur

/-- Scan all `.lp` and `.lean` files across project packages (plus explicit extra files) and return
    `(sortedScannedFiles, sortedUniqueClasses)`. -/
def scanProjectClasses (projectRoot : System.FilePath) (srcDirs : Array System.FilePath)
    (extraFiles : Array System.FilePath := #[]) : IO (Array System.FilePath × Array String) := do
  let mut files : Array System.FilePath := #[]
  for d in srcDirs do
    files ← walkSourceFiles d files
  for f in extraFiles do
    if (← f.pathExists) && !(← f.isDir) then
      files := files.push f
  let sortedFiles := files.qsort fun a b => Toolchain.byteLt a.toString b.toString
  let mut dedupFiles : Array System.FilePath := #[]
  for f in sortedFiles do
    if dedupFiles.isEmpty || dedupFiles.back!.toString != f.toString then
      dedupFiles := dedupFiles.push f

  let mut allTokens : Array String := #[]
  for f in dedupFiles do
    let txt ← try IO.FS.readFile f catch _ => pure ""
    let toks := extractClassesFromSource txt
    allTokens := allTokens ++ toks

  let _ := projectRoot
  let sortedToks := Toolchain.sortByteOrder allTokens
  let mut dedupToks : Array String := #[]
  for tok in sortedToks do
    if dedupToks.isEmpty || dedupToks.back! != tok then
      dedupToks := dedupToks.push tok
  return (dedupFiles, dedupToks)

/-- Tailwind v4 structural marker classes (`group`, `peer`, `dark`, `group/<name>`, `peer/<name>`)
    that act as ancestor/sibling hooks without necessarily emitting a standalone `.group { ... }` rule. -/
def isTailwindMarkerClass (tok : String) : Bool :=
  tok == "group" || tok == "peer" || tok == "dark" || tok == "light" ||
  tok == "prose" || tok == "not-prose" ||
  tok.startsWith "group/" || tok.startsWith "peer/"

/-! ## 3. Pinned Tailwind CSS v4.3.5 Binary Resolution -/

private def findNodeModulesParent (binPath : System.FilePath) : IO (Option System.FilePath) := do
  let abs ← try IO.FS.realPath binPath catch _ => pure binPath
  let rec walk (p : System.FilePath) (fuel : Nat) : Option System.FilePath :=
    match fuel with
    | 0 => none
    | n + 1 =>
      if p.fileName == some "node_modules" then some p
      else match p.parent with
        | some par => if par == p then none else walk par n
        | none => none
  -- Check both logical path (before symlink resolution, e.g. `node_modules/.bin/tailwindcss`) and real path
  match walk binPath 10 with
  | some nm => return some nm
  | none => return walk abs 10

private def probeTailwindVersion (binPath : System.FilePath) : IO String := do
  let r ← try IO.Process.output { cmd := binPath.toString, args := #["--help"] }
    catch _ => return "unknown"
  let combined := r.stdout ++ "\n" ++ r.stderr
  for line in combined.splitOn "\n" do
    let parts := line.splitOn "tailwindcss v"
    if parts.length > 1 then
      let v := strTakeWhile parts[1]! (fun c => c.isAlphanum || c == '.' || c == '-')
      if !v.isEmpty then return v
  return "4.x"

/-- Locate the pinned Tailwind CSS v4.3.5 engine (`@tailwindcss/cli` or standalone `tailwindcss` binary). -/
def resolveTailwindBinary (projectRoot : System.FilePath) (twCfg : Config.TailwindConfig) :
    IO (Except CliError ResolvedTailwindBin) := do
  let mut candidates : Array System.FilePath := #[]
  if let some b := twCfg.bin then
    if !b.isEmpty then
      let bp := if b.startsWith "/" then System.FilePath.mk b else projectRoot / b
      candidates := candidates.push bp
  if let some envBin ← IO.getEnv "LAKEPORT_TAILWIND_BIN" then
    let trimmed := strTrim envBin
    if !trimmed.isEmpty then
      candidates := candidates.push (System.FilePath.mk trimmed)
  candidates := candidates ++ #[
    Toolchain.toolchainsDir / "tailwind-4.3.5" / Toolchain.exeName "tailwindcss",
    projectRoot / "node_modules/.bin" / Toolchain.cmdName "tailwindcss",
    Toolchain.repoDir / "node_modules/.bin" / Toolchain.cmdName "tailwindcss",
    Toolchain.repoDir / "site/node_modules/.bin" / Toolchain.cmdName "tailwindcss",
    Toolchain.cacheHome / "lakeport/shared/tailwind-v4/node_modules/.bin/tailwindcss",
    Toolchain.cacheHome / "lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
  ]
  for cand in candidates do
    if (← cand.pathExists) && !(← cand.isDir) then
      let nm ← findNodeModulesParent cand
      let ver ← probeTailwindVersion cand
      return .ok { binPath := cand, nodeModulesDir := nm, version := ver }

  -- Fallback: check `tailwindcss` on PATH (portable across POSIX and Windows)
  let pathVal := (← IO.getEnv "PATH").getD ""
  let exts : Array String := if System.Platform.isWindows then #["", ".exe", ".cmd", ".bat"] else #[""]
  for rawDir in pathVal.splitOn Toolchain.pathSep do
    let dir := strTrim rawDir
    if !dir.isEmpty then
      for ext in exts do
        let found := System.FilePath.mk dir / ("tailwindcss" ++ ext)
        if (← found.pathExists) && !(← found.isDir) then
          let nm ← findNodeModulesParent found
          let ver ← probeTailwindVersion found
          return .ok { binPath := found, nodeModulesDir := nm, version := ver }

  return .error (.toolError (
    "Tailwind CSS v4 engine not found. Install `@tailwindcss/cli` + `tailwindcss` (v4.3.5) in your project, " ++
    "place `tailwindcss` on PATH, or set `LAKEPORT_TAILWIND_BIN` / `lakeport.json` `tailwind.bin`."))

/-! ## 4. Entry Preparation & Tailwind v4 Compilation -/

private def rewriteRelativeDirectivePath (baseDir : System.FilePath) (line : String) (directive : String) : String := Id.run do
  let trimmed := strTrim line
  if !trimmed.startsWith directive then return line
  let rest := strTrimStart (strDrop trimmed directive.length)
  let quote? : Option Char :=
    if rest.startsWith "\"" then some '"'
    else if rest.startsWith "'" then some '\''
    else none
  match quote? with
  | none => return line
  | some q =>
    let after := strDrop rest 1
    match after.splitOn (toString q) with
    | rel :: tail =>
      if rel.startsWith "./" || rel.startsWith "../" then
        let abs := (baseDir / rel).toString
        let qStr := toString q
        let suffix := qStr.intercalate tail
        return s!"{directive} {qStr}{abs}{qStr}{suffix}"
      else
        return line
    | [] => return line

/-- Prepare a self-contained Tailwind v4 entry CSS inside `workDir`:
    - Rewrites relative `@import "./..."` and `@source "./..."` against the original CSS file directory.
    - Forces `source(none)` on `@import "tailwindcss"` and injects `@source "<candidatesHtml>";` so Tailwind
      scans the exact extracted `.lp`/`.lean` classes cleanly without traversing `.lakeport/` or `dist/`. -/
def prepareEntryCss (rawCss : String) (origCssDir : System.FilePath)
    (candidatesHtml : System.FilePath) (extraSources : Array String) (projectRoot : System.FilePath) : String := Id.run do
  let mut outLines : Array String := #[]
  let mut sawTailwindImport := false
  let candSourceLine := s!"@source \"{candidatesHtml}\";"
  for rawLine in rawCss.splitOn "\n" do
    let t := strTrim rawLine
    if t.startsWith "@import \"tailwindcss\"" || t.startsWith "@import 'tailwindcss'" then
      sawTailwindImport := true
      if containsSub t "source(" then
        outLines := outLines.push rawLine
      else
        let rewritten :=
          if t.startsWith "@import \"tailwindcss\";" then
            rawLine.replace "@import \"tailwindcss\";" "@import \"tailwindcss\" source(none);"
          else if t.startsWith "@import 'tailwindcss';" then
            rawLine.replace "@import 'tailwindcss';" "@import 'tailwindcss' source(none);"
          else
            rawLine
        outLines := outLines.push rewritten
      outLines := outLines.push candSourceLine
      for extra in extraSources do
        let resolved := if extra.startsWith "/" then extra else (projectRoot / extra).toString
        outLines := outLines.push s!"@source \"{resolved}\";"
    else if t.startsWith "@source " then
      outLines := outLines.push (rewriteRelativeDirectivePath origCssDir rawLine "@source")
    else if t.startsWith "@import " then
      outLines := outLines.push (rewriteRelativeDirectivePath origCssDir rawLine "@import")
    else
      outLines := outLines.push rawLine

  if !sawTailwindImport then
    let mut prefixLines : Array String := #[
      "@import \"tailwindcss\" source(none);",
      candSourceLine
    ]
    for extra in extraSources do
      let resolved := if extra.startsWith "/" then extra else (projectRoot / extra).toString
      prefixLines := prefixLines.push s!"@source \"{resolved}\";"
    outLines := prefixLines ++ outLines

  return "\n".intercalate outLines.toList ++ "\n"

private def ensureNodeModulesMount (workDir : System.FilePath) (nmDir : System.FilePath) : IO Unit := do
  let mount := workDir / "node_modules"
  let targetReal ← try IO.FS.realPath nmDir catch _ => pure nmDir
  if ← Ffi.isSymlink mount.toString then
    let cur ← try IO.FS.realPath mount catch _ => pure mount
    if cur == targetReal then return ()
    if System.Platform.isWindows then
      try IO.FS.removeDir mount catch _ => Toolchain.removeDirRecursiveSafe mount
    else
      Toolchain.removeDirRecursiveSafe mount
  else if ← mount.pathExists then
    return ()
  if System.Platform.isWindows then
    let winLink := mount.toString.replace "/" "\\"
    let winTarget := targetReal.toString.replace "/" "\\"
    let r ← IO.Process.output {
      cmd := "powershell.exe"
      args := #["-NoProfile", "-NonInteractive", "-Command",
                "New-Item -ItemType Junction -Path $env:LP_JLINK -Target $env:LP_JTARGET | Out-Null"]
      env := #[("LP_JLINK", some winLink), ("LP_JTARGET", some winTarget)]
    }
    if r.exitCode != 0 then
      throw <| IO.userError s!"failed to link Tailwind node_modules ({mount} -> {targetReal}): {r.stderr}"
  else
    let r ← IO.Process.output { cmd := "/bin/ln", args := #["-s", targetReal.toString, mount.toString] }
    if r.exitCode != 0 then
      throw <| IO.userError s!"failed to link Tailwind node_modules ({mount} -> {targetReal}): {r.stderr}"

/-- Compile Tailwind CSS v4 for a Lakeport project using the pinned Tailwind v4.3.5 engine.
    Uses a content-addressed cache in `<buildDir>/tailwind/` so unchanged inputs return in <1ms. -/
def compileTailwind (cfg : Config.ResolvedConfig) (rawCss : String)
    (origCssPath : Option System.FilePath) (srcDirs : Array System.FilePath)
    (buildDir : System.FilePath) : IO (Except CliError TailwindCompileResult) := do
  let t0 ← Ffi.nowMs
  let tw := cfg.css.tailwind
  let binInfo ← match ← resolveTailwindBinary cfg.root tw with
    | .ok b => pure b
    | .error e => return .error e

  let workDir := buildDir / "tailwind"
  let tmpDir := workDir / "tmp"
  IO.FS.createDirAll tmpDir
  if let some nm := binInfo.nodeModulesDir then
    try
      ensureNodeModulesMount workDir nm
    catch e =>
      return .error (.toolError e.toString)

  let (scannedFiles, classes) ← scanProjectClasses cfg.root srcDirs #[]
  let candidatesHtml := workDir / "candidates.html"
  let htmlContent :=
    "<!-- Generated by Lakeport Tailwind v4 scanner; do not edit -->\n" ++
    "<div class=\"" ++ " ".intercalate classes.toList ++ "\"></div>\n"
  IO.FS.writeFile candidatesHtml htmlContent

  let origDir := match origCssPath with
    | some p => p.parent.getD cfg.root
    | none => cfg.root
  let entryCssText := prepareEntryCss rawCss origDir candidatesHtml tw.sources cfg.root
  let entryCssPath := workDir / "entry.css"
  IO.FS.writeFile entryCssPath entryCssText

  let outCssPath := workDir / "compiled.css"
  let outMapPath := workDir / "compiled.css.map"
  let keyPath := workDir / "cache-key.txt"

  let optimize := tw.optimize || cfg.release
  let minify := tw.minify
  let emitMap := tw.sourceMap
  let cacheInput :=
    s!"v1\nbin={binInfo.binPath}\nver={binInfo.version}\nopt={optimize}\nmin={minify}\nmap={emitMap}\n" ++
    s!"entry={Ffi.sha256Str entryCssText}\ncand={Ffi.sha256Str htmlContent}\n"
  let cacheKey := Ffi.sha256Str cacheInput

  if (← keyPath.pathExists) && (← outCssPath.pathExists) then
    let prevKey := strTrim (← IO.FS.readFile keyPath)
    if prevKey == cacheKey then
      let cachedCss ← IO.FS.readFile outCssPath
      let mapOpt ← if emitMap && (← outMapPath.pathExists) then some <$> IO.FS.readFile outMapPath else pure none
      let t1 ← Ffi.nowMs
      return .ok {
        css := cachedCss
        sourceMap := mapOpt
        classesScanned := classes
        scannedFiles
        cached := true
        elapsedMs := (t1 - t0).toNat
        binaryPath := binInfo.binPath.toString
        version := binInfo.version
      }

  let mut args : Array String := #[
    "-i", entryCssPath.toString,
    "-o", outCssPath.toString,
    "--cwd", workDir.toString,
    "--silent"
  ]
  if minify then
    args := args.push "--minify"
  else if optimize then
    args := args.push "--optimize"
  if emitMap then
    args := args.push "--map"

  let mut env : Array (String × Option String) := #[("TMPDIR", some tmpDir.toString)]
  if let some nm := binInfo.nodeModulesDir then
    env := env.push ("NODE_PATH", some nm.toString)

  let runRes ← try
      IO.Process.output { cmd := binInfo.binPath.toString, args, env }
    catch e =>
      return .error (.toolError s!"failed to invoke Tailwind CLI ({binInfo.binPath}): {e}")

  if runRes.exitCode != 0 then
    let detail := strTrim (runRes.stderr ++ "\n" ++ runRes.stdout)
    let fileStr := (origCssPath.map (·.toString)).getD "tailwind.css"
    return .error (.buildFailed #[{
      file := fileStr, line := 1, col := 1,
      message := s!"Tailwind CSS v4 compilation failed (exit {runRes.exitCode}): {detail}",
      code := "tailwind"
    }] "tailwind")

  let compiledCss ← IO.FS.readFile outCssPath
  let mapOpt ← if emitMap && (← outMapPath.pathExists) then some <$> IO.FS.readFile outMapPath else pure none
  IO.FS.writeFile keyPath (cacheKey ++ "\n")
  let t1 ← Ffi.nowMs
  let mut warnings : Array String := #[]
  let stderrTrim := strTrim runRes.stderr
  if !stderrTrim.isEmpty then
    warnings := warnings.push stderrTrim

  return .ok {
    css := compiledCss
    sourceMap := mapOpt
    classesScanned := classes
    scannedFiles
    cached := false
    elapsedMs := (t1 - t0).toNat
    binaryPath := binInfo.binPath.toString
    version := binInfo.version
    warnings
  }

end LakeportCli.Tailwind
