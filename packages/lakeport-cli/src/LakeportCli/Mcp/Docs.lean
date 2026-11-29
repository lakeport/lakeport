import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project

/-!
# `LakeportCli.Mcp.Docs` — Offline Documentation, API Reference & CLI (`lakeport docs` / `lakeport_docs`)

Single offline documentation and search engine shared by:
- The MCP `lakeport_docs` tool (`queryDocs`, `readDocByPath`)
- The `lakeport docs` CLI subcommand (`lakeport docs`, `lakeport docs <slug>`,
  `lakeport docs search <query>`, `lakeport docs api <Name>`, with optional `--json`)

Works in both a Lakeport monorepo checkout (`docs/`, `site/content/docs/`, `packages/`)
and a consumer install where `Toolchain.repoDir` resolves to `runtime/sdk` (`runtime/sdk/docs/`
and `runtime/sdk/packages/`). See `docs/implementation/docs-bundle-layout.md`.
-/
namespace LakeportCli.Mcp.Docs

private def containsSub (s sub : String) : Bool :=
  !sub.isEmpty && (s.splitOn sub).length > 1

private def countSubOccurrences (hay needle : String) : Nat :=
  if needle.isEmpty then 0 else (hay.splitOn needle).length - 1

/-- Canonical cookbook topic slugs shared across docs, compiler hints, and `llms.txt`. -/
def canonicalCookbookSlugs : Array (String × String) := #[
  ("http-json", "HTTP requests, headers, responses, and JSON codecs"),
  ("kv-storage", "Persistent key-value storage (kvGet/kvSet/kvDelete)"),
  ("timers", "Timers, sleepMs, debouncing, and retry backoff"),
  ("outbox", "Durable idempotent client outbox and unknownOutcome reconciliation"),
  ("effect-limits", "Effect payload limits, LPDT codec bounds, and host buffer capacities"),
  ("json-codec", "LakeportJson parsing, serialization, ToJson/FromJson, and LawfulJsonCodec"),
  ("elements", "StyledView elements, forms, SVG, images, and attributes"),
  ("events-and-units", "Element events, payloads, and milli-pixel coordinate units"),
  ("keyboard-focus", "KeyData, focus management, FocusTrap, and RovingTabIndex"),
  ("virtual-lists", "VirtualWindow.virtualSlice and scrollTopPx pixel conversion"),
  ("routing-startup", "LakeportRouter URL codecs, RouterState, and startup navigation"),
  ("command-limits", "Session2.Profile, BatchBounds, and commandTooMany/commandTotalTooLarge"),
  ("test-ids-a11y", "data-testid attributes, A11yProps, and WAI-ARIA roles"),
  ("lpcss", "CSS compilation, compile-lpcss, inspect-lpcss, and scoped modules"),
  ("lean-string", "Lean 4.35 String API quick reference"),
  ("proofs-opt-in", "Opt-in proofs: building apps without proofs and adding laws later"),
  ("tactic-recipes", "Tactic recipes for state-machine and codec laws"),
  ("lp-elaboration-errors", "Common .lp elaboration errors and dotted-identifier fixes")
]

structure DocsRoots where
  docsDir : Option System.FilePath
  cookbookDir : Option System.FilePath
  apiDir : Option System.FilePath
  chaptersDir : Option System.FilePath
  manifestPath : Option System.FilePath
  repoRoot : System.FilePath
  envOverride : Bool := false
  deriving Inhabited

/-- Resolve documentation directories in deterministic priority order:
    1. `LAKEPORT_DOCS_DIR` (explicit override)
    2. `<Toolchain.repoDir>/docs` (monorepo `docs/` or consumer `toolchains/repo/docs` → `runtime/sdk/docs/`)
    3. `<Toolchain.toolchainsDir>/runtime/sdk/docs` (direct consumer bundle fallback)
    4. `<Toolchain.cliDir>/docs` (optional CLI-adjacent docs) -/
def resolveDocsRoots : IO DocsRoots := do
  let repo := Toolchain.repoDir
  let envDocsOpt : Option String :=
    match ← IO.getEnv "LAKEPORT_DOCS_DIR" with
    | some v =>
      let t := strTrim v
      if t.isEmpty then none else some t
    | none => none
  let mut docsDirOpt : Option System.FilePath := none
  let mut isOverride := false
  if let some envDir := envDocsOpt then
    isOverride := true
    let fp := System.FilePath.mk envDir
    if (← fp.pathExists) && (← fp.isDir) then
      docsDirOpt := some fp
  else
    let candidates : Array System.FilePath := #[
      repo / "docs",
      Toolchain.toolchainsDir / "runtime/sdk/docs",
      Toolchain.cliDir / "docs"
    ]
    for c in candidates do
      if (← c.pathExists) && (← c.isDir) then
        docsDirOpt := some c
        break

  let existingDir? (p : System.FilePath) : IO (Option System.FilePath) := do
    if (← p.pathExists) && (← p.isDir) then pure (some p) else pure none

  let existingFile? (p : System.FilePath) : IO (Option System.FilePath) := do
    if (← p.pathExists) && !(← p.isDir) then pure (some p) else pure none

  let cookbookDir ← match docsDirOpt with
    | some d => existingDir? (d / "cookbook")
    | none => pure none
  let apiDir ← match docsDirOpt with
    | some d => existingDir? (d / "api")
    | none => pure none
  let bundledChapters ← match docsDirOpt with
    | some d => existingDir? (d / "chapters")
    | none => pure none
  let chaptersDir ← match bundledChapters with
    | some c => pure (some c)
    | none =>
      if isOverride then pure none
      else existingDir? (repo / "site/content/docs")
  let manifestPath ← match docsDirOpt with
    | some d => existingFile? (d / "manifest.json")
    | none => pure none

  return {
    docsDir := docsDirOpt
    cookbookDir
    apiDir
    chaptersDir
    manifestPath
    repoRoot := repo
    envOverride := isOverride
  }

structure DocSection where
  absPath : String
  relPath : String
  category : String
  docTitle : String
  heading : String
  line : Nat
  body : String
  priorityBoost : Nat := 0
  deriving Inhabited

structure DocEntry where
  absPath : String
  relPath : String
  category : String
  title : String
  sectionCount : Nat
  bytes : Nat
  deriving Inhabited

structure TopicInfo where
  slug : String
  aliases : Array String := #[]
  category : String   -- "cookbook" | "chapter" | "api" | "doc"
  title : String
  summary : String := ""
  path : Option System.FilePath := none
  relPath : String := ""
  available : Bool := true
  deriving Inhabited

structure ApiDeclInfo where
  name : String
  shortName : String
  pkg : String
  modName : String
  ns : String
  kind : String
  isProof : Bool
  parent : Option String := none
  signature : String
  docstring : String
  sourceFile : String
  sourceLine : Nat
  source : String
  deriving Inhabited

private def relDisplayPath (roots : DocsRoots) (p : System.FilePath) : String :=
  let s := p.toString
  let repoPfx := roots.repoRoot.toString ++ "/"
  if s.startsWith repoPfx then strDrop s repoPfx.length
  else
    match roots.docsDir with
    | some dd =>
      let dPfx := dd.toString ++ "/"
      if s.startsWith dPfx then "docs/" ++ strDrop s dPfx.length else s
    | none => s

private def stripExt (name : String) : String :=
  if name.endsWith ".mdx" then strTake name (name.length - 4)
  else if name.endsWith ".md" then strTake name (name.length - 3)
  else name

private def stripLeadingNumPrefix (stem : String) : String :=
  let cs := stem.toList
  let rest := cs.dropWhile Char.isDigit
  match rest with
  | '-' :: tail =>
    if tail.isEmpty then stem else String.ofList tail
  | _ => stem

private def camelToKebab (s : String) : String := Id.run do
  let mut out : Array Char := #[]
  let cs := s.toList.toArray
  for i in [0:cs.size] do
    let c := cs[i]!
    if c.isUpper then
      if i > 0 then
        let prev := cs[i - 1]!
        if prev.isLower || prev.isDigit then
          out := out.push '-'
      out := out.push c.toLower
    else
      out := out.push c
  return String.ofList out.toList

/-- Parse optional YAML frontmatter (`--- ... ---`), returning `(titleOpt, summaryOpt, bodyWithoutFrontmatter)`. -/
private def parseFrontmatter (raw : String) : Option String × Option String × String := Id.run do
  let lines := (raw.splitOn "\n").toArray
  if lines.size < 3 || strTrim lines[0]! != "---" then
    return (none, none, raw)
  let mut endIdx : Option Nat := none
  let mut titleOpt : Option String := none
  let mut summaryOpt : Option String := none
  for i in [1:lines.size] do
    let t := strTrim lines[i]!
    if t == "---" then
      endIdx := some i
      break
    let stripQuotes (v : String) : String :=
      let s := strTrim v
      if s.length >= 2 && ((s.startsWith "\"" && s.endsWith "\"") || (s.startsWith "'" && s.endsWith "'")) then
        strTake (strDrop s 1) (s.length - 2)
      else s
    if t.startsWith "title:" then
      titleOpt := some (stripQuotes (strDrop t 6))
    else if t.startsWith "summary:" then
      summaryOpt := some (stripQuotes (strDrop t 8))
    else if t.startsWith "description:" && summaryOpt.isNone then
      summaryOpt := some (stripQuotes (strDrop t 12))
  match endIdx with
  | none => return (none, none, raw)
  | some ei =>
    let rest := lines.extract (ei + 1) lines.size
    let body := strTrimStart ("\n".intercalate rest.toList)
    return (titleOpt, summaryOpt, body)

private def firstH1Title (raw : String) (fallback : String) : String := Id.run do
  let (fmTitle, _, body) := parseFrontmatter raw
  if let some t := fmTitle then
    if !t.isEmpty then return t
  for l in body.splitOn "\n" do
    let t := strTrim l
    if t.startsWith "# " then
      let h := strTrim (strDrop t 2)
      if !h.isEmpty then return h
  return fallback

/-- Split a Markdown/MDX document into heading-delimited `DocSection` chunks with 1-based line numbers. -/
private def parseMarkdownSections (roots : DocsRoots) (fp : System.FilePath) (category : String)
    (priorityBoost : Nat) (raw : String) : Array DocSection := Id.run do
  let absStr := fp.toString
  let relStr := relDisplayPath roots fp
  let lines := (raw.splitOn "\n").toArray
  let docTitle := firstH1Title raw (fp.fileName.getD relStr)

  -- Skip YAML frontmatter lines while keeping exact 1-based line numbers
  let mut startIdx : Nat := 0
  if lines.size >= 3 && strTrim lines[0]! == "---" then
    for i in [1:lines.size] do
      if strTrim lines[i]! == "---" then
        startIdx := i + 1
        break

  let mut sections : Array DocSection := #[]
  let mut curHeading := docTitle
  let mut curStartLine : Nat := startIdx + 1
  let mut curLines : Array String := #[]

  for idx in [startIdx:lines.size] do
    let l := lines[idx]!
    let t := strTrimStart l
    let isH1 := t.startsWith "# "
    let isH2 := t.startsWith "## "
    let isH3 := t.startsWith "### "
    if isH1 || isH2 || isH3 then
      let bodyText := strTrim ("\n".intercalate curLines.toList)
      if !bodyText.isEmpty then
        sections := sections.push {
          absPath := absStr
          relPath := relStr
          category
          docTitle
          heading := curHeading
          line := curStartLine
          body := bodyText
          priorityBoost
        }
      let dropLen := if isH3 then 4 else if isH2 then 3 else 2
      curHeading := strTrim (strDrop t dropLen)
      curStartLine := idx + 1
      curLines := #[l]
    else
      curLines := curLines.push l

  let tailBody := strTrim ("\n".intercalate curLines.toList)
  if !tailBody.isEmpty || sections.isEmpty then
    sections := sections.push {
      absPath := absStr
      relPath := relStr
      category
      docTitle
      heading := curHeading
      line := curStartLine
      body := tailBody
      priorityBoost
    }
  return sections

/-- Extract concise API & theorem reference sections from an SDK `.lean` source file. -/
private def parseSdkLeanReference (roots : DocsRoots) (fp : System.FilePath) (pkgName : String) (raw : String) :
    Array DocSection := Id.run do
  let absStr := fp.toString
  let relStr := relDisplayPath roots fp
  let lines := (raw.splitOn "\n").toArray
  let title := s!"{pkgName} ({fp.fileName.getD relStr})"
  let mut declSummaries : Array String := #[]
  let mut firstDeclLine : Nat := 1
  for idx in [0:lines.size] do
    let t := strTrim lines[idx]!
    if t.startsWith "/-- " || t.startsWith "structure " || t.startsWith "inductive " ||
       t.startsWith "class " || t.startsWith "def " || t.startsWith "abbrev " ||
       t.startsWith "theorem " || t.startsWith "instance " then
      if declSummaries.isEmpty then firstDeclLine := idx + 1
      declSummaries := declSummaries.push s!"L{idx + 1}: {strTake t 160}"
  if declSummaries.isEmpty then
    return #[{
      absPath := absStr
      relPath := relStr
      category := "sdk"
      docTitle := title
      heading := s!"{title} — Module Source"
      line := 1
      body := strTake raw 2000
      priorityBoost := 6
    }]
  return #[{
    absPath := absStr
    relPath := relStr
    category := "sdk"
    docTitle := title
    heading := s!"{title} — Public Types, Functions & Theorems"
    line := firstDeclLine
    body := "\n".intercalate (declSummaries.extract 0 (Nat.min 80 declSummaries.size)).toList
    priorityBoost := 8
  }]

private partial def collectLeanFilesIn (dir : System.FilePath) : IO (Array System.FilePath) := do
  if !(← dir.pathExists) || !(← dir.isDir) then return #[]
  let mut acc : Array System.FilePath := #[]
  for e in (← dir.readDir) do
    if Project.excludedDirs.contains e.fileName then continue
    if ← e.path.isDir then
      acc := acc ++ (← collectLeanFilesIn e.path)
    else if e.fileName.endsWith ".lean" then
      acc := acc.push e.path
  return acc.qsort (fun a b => Toolchain.byteLt a.toString b.toString)

/-- Collect all local Markdown/MDX docs, cookbook recipes, generated API docs, chapters, and SDK Lean modules. -/
def loadCorpus (categoryFilter : Option String := none) : IO (Array DocEntry × Array DocSection) := do
  let roots ← resolveDocsRoots
  let repo := roots.repoRoot
  let mut candidates : Array (System.FilePath × String × Nat) := #[]

  -- 1. Cookbook pages (`docs/cookbook/*.md` or `runtime/sdk/docs/cookbook/*.md`)
  if let some cbDir := roots.cookbookDir then
    for e in (← cbDir.readDir) do
      if e.fileName.endsWith ".md" then
        candidates := candidates.push (e.path, "cookbook", 16)

  -- 2. Generated API reference pages (`docs/api/*.md` or `runtime/sdk/docs/api/*.md`)
  if let some aDir := roots.apiDir then
    for e in (← aDir.readDir) do
      if e.fileName.endsWith ".md" then
        candidates := candidates.push (e.path, "api", 14)

  -- 3. Guide chapters (`runtime/sdk/docs/chapters/*.mdx` or `site/content/docs/*.mdx`)
  if let some chDir := roots.chaptersDir then
    for e in (← chDir.readDir) do
      if e.fileName.endsWith ".mdx" || e.fileName.endsWith ".md" then
        candidates := candidates.push (e.path, "chapters", 13)

  -- 4. Top-level `docs/*.md` (architecture, roadmap, mcp, etc.)
  if let some docsDir := roots.docsDir then
    for e in (← docsDir.readDir) do
      if e.fileName.endsWith ".md" then
        let cat := if e.fileName == "mcp.md" then "mcp" else "architecture"
        candidates := candidates.push (e.path, cat, 12)

    -- Research and implementation specs (when present in monorepo)
    if !roots.envOverride then
      let resDir := docsDir / "research"
      if (← resDir.pathExists) && (← resDir.isDir) then
        for e in (← resDir.readDir) do
          if e.fileName.endsWith ".md" then
            candidates := candidates.push (e.path, "research", 7)

      let implDir := docsDir / "implementation"
      if (← implDir.pathExists) && (← implDir.isDir) then
        for e in (← implDir.readDir) do
          if e.fileName.endsWith ".md" then
            let boost :=
              if e.fileName.startsWith "135-" || e.fileName.startsWith "136-" ||
                 e.fileName.startsWith "137-" || e.fileName.startsWith "138-" ||
                 e.fileName.startsWith "139-" || e.fileName.startsWith "140-" ||
                 e.fileName.startsWith "141-" || e.fileName.startsWith "142-" ||
                 e.fileName.startsWith "143-" || e.fileName.startsWith "145-" ||
                 e.fileName.startsWith "147-" || e.fileName.startsWith "148-" then 8
              else 2
            candidates := candidates.push (e.path, "implementation", boost)

  -- 5. Root overview & package READMEs (skip when isolated via `LAKEPORT_DOCS_DIR`)
  if !roots.envOverride then
    for fn in #["README.md", "AGENTS.md"] do
      let p := repo / fn
      if ← p.pathExists then
        candidates := candidates.push (p, "overview", 10)

    let pkgsDir := repo / "packages"
    if (← pkgsDir.pathExists) && (← pkgsDir.isDir) then
      for pe in (← pkgsDir.readDir) do
        if ← pe.path.isDir then
          for docFn in #["README.md", "SPEC.md", "INTERFACE.md"] do
            let rfp := pe.path / docFn
            if ← rfp.pathExists then
              let cat := if pe.fileName == "lakeport-cli" then "cli" else "sdk"
              candidates := candidates.push (rfp, cat, 10)

  candidates := candidates.qsort fun (a, _, _) (b, _, _) => Toolchain.byteLt a.toString b.toString

  let mut docEntries : Array DocEntry := #[]
  let mut allSections : Array DocSection := #[]

  for (fp, cat, boost) in candidates do
    if let some cf := categoryFilter then
      if cf != cat then continue
    let raw ← try IO.FS.readFile fp catch _ => pure ""
    if raw.isEmpty then continue
    let secs := parseMarkdownSections roots fp cat boost raw
    let title := secs[0]?.map (·.docTitle) |>.getD (fp.fileName.getD "")
    docEntries := docEntries.push {
      absPath := fp.toString
      relPath := relDisplayPath roots fp
      category := cat
      title
      sectionCount := secs.size
      bytes := raw.utf8ByteSize
    }
    allSections := allSections ++ secs

  -- 6. SDK `.lean` public contract & theorem references (`lakeport-style`, `lakeport-router`, `lakeport-effects`, ...)
  let includeSdk := !roots.envOverride && match categoryFilter with
    | none => true
    | some c => c == "sdk"
  if includeSdk then
    for sdkRoot in Toolchain.sdkPackages do
      let pkgName := sdkRoot.fileName.getD "sdk"
      let leanFiles ← collectLeanFilesIn sdkRoot
      for lfp in leanFiles do
        let raw ← try IO.FS.readFile lfp catch _ => pure ""
        if raw.isEmpty then continue
        let secs := parseSdkLeanReference roots lfp pkgName raw
        docEntries := docEntries.push {
          absPath := lfp.toString
          relPath := relDisplayPath roots lfp
          category := "sdk"
          title := secs[0]?.map (·.docTitle) |>.getD pkgName
          sectionCount := secs.size
          bytes := raw.utf8ByteSize
        }
        allSections := allSections ++ secs

  return (docEntries, allSections)

/-- Tokenize a search query into lowercase non-empty keywords. -/
private def tokenizeQuery (q : String) : Array String := Id.run do
  let lower := q.toLower
  let cleaned := String.ofList <| lower.toList.map fun c =>
    if c.isAlphanum || c == '_' || c == '-' || c == '.' || c == '/' || c == ':' then c else ' '
  let parts := (cleaned.splitOn " ").map strTrim |>.filter (fun s => s.length >= 2)
  let mut uniq : Array String := #[]
  for p in parts do
    if !uniq.contains p then uniq := uniq.push p
  return uniq

/-- Build a focused ~600-character excerpt centered around the first keyword hit in `sec.body`. -/
private def buildExcerpt (body : String) (terms : Array String) (maxLen : Nat := 600) : String := Id.run do
  if body.length <= maxLen then return body
  let bodyLower := body.toLower
  let mut bestIdx : Option Nat := none
  for t in terms do
    let parts := bodyLower.splitOn t
    if parts.length > 1 then
      let pos := parts[0]!.length
      match bestIdx with
      | none => bestIdx := some pos
      | some prev => if pos < prev then bestIdx := some pos
  let center := bestIdx.getD 0
  let start := if center > 120 then center - 120 else 0
  let slice := strTake (strDrop body start) maxLen
  let prefixEllipsis := if start > 0 then "…" else ""
  let suffixEllipsis := if start + maxLen < body.length then "…" else ""
  return prefixEllipsis ++ strTrim slice ++ suffixEllipsis

/-- Score a `DocSection` against query phrase & tokens. Returns `0` when nothing matches. -/
private def scoreSection (sec : DocSection) (rawQueryLower : String) (terms : Array String) : Nat := Id.run do
  if terms.isEmpty then return 0
  let pathLower := sec.relPath.toLower
  let titleLower := sec.docTitle.toLower
  let headLower := sec.heading.toLower
  let bodyLower := sec.body.toLower

  let mut matchedTerms : Nat := 0
  let mut score : Nat := 0

  if !rawQueryLower.isEmpty && rawQueryLower.length >= 3 then
    if containsSub headLower rawQueryLower then score := score + 25
    else if containsSub titleLower rawQueryLower then score := score + 20
    else if containsSub pathLower rawQueryLower then score := score + 18
    else if containsSub bodyLower rawQueryLower then score := score + 15

  for t in terms do
    let inHead := containsSub headLower t
    let inTitle := containsSub titleLower t
    let inPath := containsSub pathLower t
    let bodyHits := countSubOccurrences bodyLower t
    if inHead || inTitle || inPath || bodyHits > 0 then
      matchedTerms := matchedTerms + 1
      if inHead then score := score + 12
      if inTitle then score := score + 9
      if inPath then score := score + 10
      score := score + Nat.min 10 (bodyHits * 2)

  if matchedTerms == 0 then return 0
  -- Bonus when ALL query keywords appear in the same section
  if matchedTerms == terms.size && terms.size > 1 then
    score := score + 18
  return score + sec.priorityBoost

private def isInsideRoot (root target : System.FilePath) : IO Bool := do
  if !(← root.pathExists) then return false
  let realRoot ← try IO.FS.realPath root catch _ => return false
  let pfx := if realRoot.toString.endsWith "/" then realRoot.toString else realRoot.toString ++ "/"
  return target.toString.startsWith pfx

/-- Read a specific documentation file inside `Toolchain.repoDir` or `docsDir` (with path-traversal protection). -/
def readDocByPath (requestedPath : String) (maxChars : Nat := 12000) : IO (Except String Lean.Json) := do
  let roots ← resolveDocsRoots
  let reqTrim := strTrim requestedPath
  let cand ←
    if (System.FilePath.mk reqTrim).isAbsolute then
      pure (System.FilePath.mk reqTrim)
    else
      let repoCand := roots.repoRoot / reqTrim
      if ← repoCand.pathExists then pure repoCand
      else match roots.docsDir with
        | some dd => pure (dd / reqTrim)
        | none => pure repoCand
  if !(← cand.pathExists) || (← cand.isDir) then
    return .error s!"documentation file not found: '{reqTrim}'"
  let realTarget ← IO.FS.realPath cand
  let okRepo ← isInsideRoot roots.repoRoot realTarget
  let okDocs ← match roots.docsDir with
    | some dd => isInsideRoot dd realTarget
    | none => pure false
  if !okRepo && !okDocs then
    return .error s!"refusing to read path outside Lakeport repository: '{reqTrim}'"
  let raw ← IO.FS.readFile realTarget
  let secs := parseMarkdownSections roots realTarget "document" 0 raw
  let truncated := raw.length > maxChars
  let content := if truncated then strTake raw maxChars ++ "\n\n… [truncated; narrow with query or increase maxChars]" else raw
  return .ok <| Lean.Json.mkObj [
    ("mode", .str "read"),
    ("path", .str realTarget.toString),
    ("relPath", .str (relDisplayPath roots realTarget)),
    ("totalChars", .num raw.length),
    ("truncated", .bool truncated),
    ("sections", .arr (secs.map fun s =>
      Lean.Json.mkObj [("heading", .str s.heading), ("line", .num s.line)])),
    ("content", .str content)
  ]

/-- Execute `lakeport_docs`:
    1. If `path` is provided, reads that specific local doc/SDK file with section table-of-contents.
    2. If `query` is provided, runs ranked multi-keyword search across all docs + cookbook + API + chapters + SDK modules.
    3. Otherwise, returns a categorized catalog of Lakeport's authoritative documentation & SDK packages. -/
def queryDocs (queryOpt : Option String := none) (pathOpt : Option String := none)
    (categoryOpt : Option String := none) (limit : Nat := 12) (maxChars : Nat := 12000) :
    IO (Except String Lean.Json) := do
  if let some p := pathOpt then
    return ← readDocByPath p (Nat.max 512 (Nat.min maxChars 65536))

  let cappedLimit := Nat.max 1 (Nat.min limit 50)
  let (entries, sections) ← loadCorpus categoryOpt

  match queryOpt with
  | none =>
    let featured := entries.filter fun e =>
      e.category == "cookbook" || e.category == "api" || e.category == "chapters" ||
      e.category == "overview" || e.category == "architecture" || e.category == "mcp" ||
      e.category == "sdk" || e.category == "cli"
    return .ok <| Lean.Json.mkObj [
      ("mode", .str "catalog"),
      ("repoRoot", .str Toolchain.repoDir.toString),
      ("totalIndexedFiles", .num entries.size),
      ("totalIndexedSections", .num sections.size),
      ("categories", .arr (#["cookbook", "api", "chapters", "overview", "architecture", "mcp", "sdk", "cli", "research", "implementation"].map .str)),
      ("documents", .arr ((featured.extract 0 (Nat.min cappedLimit featured.size)).map fun e =>
        Lean.Json.mkObj [
          ("path", .str e.absPath),
          ("relPath", .str e.relPath),
          ("category", .str e.category),
          ("title", .str e.title),
          ("sectionCount", .num e.sectionCount),
          ("bytes", .num e.bytes)
        ]))
    ]
  | some q =>
    let qLower := (strTrim q).toLower
    let terms := tokenizeQuery q
    let mut scored : Array (Nat × DocSection) := #[]
    for sec in sections do
      let sc := scoreSection sec qLower terms
      if sc > 0 then
        scored := scored.push (sc, sec)
    scored := scored.qsort fun (sa, a) (sb, b) =>
      if sa != sb then sa > sb
      else if a.relPath != b.relPath then Toolchain.byteLt a.relPath b.relPath
      else a.line < b.line
    let top := scored.extract 0 (Nat.min cappedLimit scored.size)
    let resultsJson := top.map fun (sc, sec) =>
      Lean.Json.mkObj [
        ("path", .str sec.absPath),
        ("relPath", .str sec.relPath),
        ("category", .str sec.category),
        ("title", .str sec.docTitle),
        ("sectionHeading", .str sec.heading),
        ("line", .num sec.line),
        ("score", .num sc),
        ("excerpt", .str (buildExcerpt sec.body terms))
      ]
    return .ok <| Lean.Json.mkObj [
      ("mode", .str "search"),
      ("query", .str q),
      ("keywords", .arr (terms.map .str)),
      ("totalMatches", .num scored.size),
      ("returnedCount", .num resultsJson.size),
      ("results", .arr resultsJson)
    ]

/-! ## Near-Match Similarity (Levenshtein + Prefix/Substring) -/

private def editDistance (a b : String) : Nat := Id.run do
  let ca := a.toLower.toList.toArray
  let cb := b.toLower.toList.toArray
  let n := ca.size
  let m := cb.size
  if n == 0 then return m
  if m == 0 then return n
  let mut prev : Array Nat := Array.ofFn (n := m + 1) fun i => i.val
  let mut curr : Array Nat := Array.replicate (m + 1) 0
  for i in [0:n] do
    curr := curr.set! 0 (i + 1)
    for j in [0:m] do
      let cost := if ca[i]! == cb[j]! then 0 else 1
      let delCost := prev[j + 1]! + 1
      let insCost := curr[j]! + 1
      let subCost := prev[j]! + cost
      curr := curr.set! (j + 1) (Nat.min delCost (Nat.min insCost subCost))
    prev := curr
  return prev[m]!

/-- Lower score is closer. Returns `none` when completely unrelated. -/
private def nearMatchDistance (query candidate : String) : Option Nat := Id.run do
  let q := query.toLower
  let c := candidate.toLower
  if q.isEmpty || c.isEmpty then return none
  if c == q then return some 0
  if c.startsWith q || q.startsWith c then
    return some (1 + (if c.length >= q.length then c.length - q.length else q.length - c.length))
  if containsSub c q || containsSub q c then
    return some (2 + (if c.length >= q.length then c.length - q.length else q.length - c.length))
  let dist := editDistance q c
  let maxLen := Nat.max q.length c.length
  let threshold := Nat.max 3 ((maxLen + 1) / 2)
  -- Also check last dot-segment for qualified Lean names (e.g. `StyledApp.prof` vs `LakeportStyle.StyledApp.profile`)
  let parts := c.splitOn "."
  let tail1 := parts.getLast?.getD c
  let tail2 :=
    if parts.length >= 2 then
      let rev := parts.reverse
      s!"{rev[1]!}.{rev[0]!}"
    else c
  let distTail := Nat.min (editDistance q tail1) (editDistance q tail2)
  let best := Nat.min dist distTail
  if best <= threshold then
    return some (best * 4)
  return none

private def rankNearMatches (query : String) (candidates : Array String) (limit : Nat := 5) : Array String := Id.run do
  let mut scored : Array (Nat × String) := #[]
  let mut seen : Array String := #[]
  for cand in candidates do
    if seen.contains cand then continue
    seen := seen.push cand
    if let some d := nearMatchDistance query cand then
      scored := scored.push (d, cand)
  scored := scored.qsort fun (da, a) (db, b) =>
    if da != db then da < db else Toolchain.byteLt a b
  return (scored.extract 0 (Nat.min limit scored.size)).map (·.2)

/-! ## Topic Discovery (`lakeport docs` / `lakeport docs <slug>`) -/

/-- Discover all cookbook slugs (canonical + files on disk), guide chapters, API packages, and top-level docs. -/
def discoverTopics (roots : DocsRoots) : IO (Array TopicInfo) := do
  let mut topics : Array TopicInfo := #[]

  -- 1. Cookbook pages: scan `cookbookDir/*.md`, merged with canonical slugs from WORKER-COMMON.md
  let mut foundCookbookFiles : Array (String × System.FilePath) := #[]
  if let some cbDir := roots.cookbookDir then
    let mut entries := (← cbDir.readDir).filter fun e => e.fileName.endsWith ".md"
    entries := entries.qsort fun a b => Toolchain.byteLt a.fileName b.fileName
    for e in entries do
      let slug := stripExt e.fileName
      foundCookbookFiles := foundCookbookFiles.push (slug, e.path)

  let mut emittedCookbook : Array String := #[]
  for (slug, defaultSummary) in canonicalCookbookSlugs do
    emittedCookbook := emittedCookbook.push slug
    match foundCookbookFiles.find? (fun (s, _) => s == slug) with
    | some (_, fp) =>
      let raw ← try IO.FS.readFile fp catch _ => pure ""
      let (_, fmSummary, _) := parseFrontmatter raw
      topics := topics.push {
        slug
        aliases := #[s!"cookbook/{slug}"]
        category := "cookbook"
        title := firstH1Title raw slug
        summary := fmSummary.getD defaultSummary
        path := some fp
        relPath := relDisplayPath roots fp
        available := true
      }
    | none =>
      topics := topics.push {
        slug
        aliases := #[s!"cookbook/{slug}"]
        category := "cookbook"
        title := slug
        summary := defaultSummary
        path := none
        relPath := s!"docs/cookbook/{slug}.md"
        available := false
      }

  -- Any additional cookbook pages beyond canonical list
  for (slug, fp) in foundCookbookFiles do
    if !emittedCookbook.contains slug then
      let raw ← try IO.FS.readFile fp catch _ => pure ""
      let (_, fmSummary, _) := parseFrontmatter raw
      topics := topics.push {
        slug
        aliases := #[s!"cookbook/{slug}"]
        category := "cookbook"
        title := firstH1Title raw slug
        summary := fmSummary.getD ""
        path := some fp
        relPath := relDisplayPath roots fp
        available := true
      }

  -- 2. Guide chapters (`chapters/*.mdx` or `site/content/docs/*.mdx`)
  if let some chDir := roots.chaptersDir then
    let mut entries := (← chDir.readDir).filter fun e => e.fileName.endsWith ".mdx" || e.fileName.endsWith ".md"
    entries := entries.qsort fun a b => Toolchain.byteLt a.fileName b.fileName
    for e in entries do
      let raw ← try IO.FS.readFile e.path catch _ => pure ""
      let stem := stripExt e.fileName
      let slug := stripLeadingNumPrefix stem
      let (_, fmSummary, _) := parseFrontmatter raw
      let aliases := if slug == stem then #[s!"chapters/{slug}"] else #[stem, s!"chapters/{slug}"]
      topics := topics.push {
        slug
        aliases
        category := "chapter"
        title := firstH1Title raw slug
        summary := fmSummary.getD ""
        path := some e.path
        relPath := relDisplayPath roots e.path
        available := true
      }

  -- 3. Generated API package pages (`api/<Package>.md`)
  if let some aDir := roots.apiDir then
    let mut entries := (← aDir.readDir).filter fun e => e.fileName.endsWith ".md"
    entries := entries.qsort fun a b => Toolchain.byteLt a.fileName b.fileName
    for e in entries do
      let raw ← try IO.FS.readFile e.path catch _ => pure ""
      let pkg := stripExt e.fileName
      let kebab := camelToKebab pkg
      let aliases := #[pkg, pkg.toLower, kebab, s!"api/{pkg.toLower}"]
      topics := topics.push {
        slug := s!"api/{pkg}"
        aliases
        category := "api"
        title := firstH1Title raw s!"{pkg} API Reference"
        summary := s!"Generated Lean API reference for {pkg}"
        path := some e.path
        relPath := relDisplayPath roots e.path
        available := true
      }

  -- 4. Top-level reference docs (`docs/*.md`)
  if let some dDir := roots.docsDir then
    let mut entries := (← dDir.readDir).filter fun e => e.fileName.endsWith ".md"
    entries := entries.qsort fun a b => Toolchain.byteLt a.fileName b.fileName
    for e in entries do
      let raw ← try IO.FS.readFile e.path catch _ => pure ""
      let stem := stripExt e.fileName
      let already := topics.any fun t => t.slug == stem
      if !already then
        topics := topics.push {
          slug := stem
          aliases := #[e.fileName]
          category := "doc"
          title := firstH1Title raw stem
          summary := ""
          path := some e.path
          relPath := relDisplayPath roots e.path
          available := true
        }

  return topics

private def findTopic (topics : Array TopicInfo) (query : String) : Option TopicInfo :=
  let q := strTrim query
  let qLower := q.toLower
  match topics.find? (fun t => t.slug == q) with
  | some t => some t
  | none =>
    match topics.find? (fun t => t.slug.toLower == qLower) with
    | some t => some t
    | none =>
      topics.find? fun t => t.aliases.any fun a => a.toLower == qLower

private def topicToJson (t : TopicInfo) : Lean.Json :=
  Lean.Json.mkObj [
    ("slug", .str t.slug),
    ("category", .str t.category),
    ("title", .str t.title),
    ("summary", .str t.summary),
    ("available", .bool t.available),
    ("relPath", .str t.relPath),
    ("path", match t.path with | some p => .str p.toString | none => .null)
  ]

/-! ## Generated API Index (`docs/api/index.json`) Lookup (`lakeport docs api <Name>`) -/

private def parseApiDeclJson (j : Lean.Json) : Option ApiDeclInfo := do
  let name ← (j.getObjValAs? String "name").toOption
  let kind ← (j.getObjValAs? String "kind").toOption
  let sig ← (j.getObjValAs? String "signature").toOption
  let doc := (j.getObjValAs? String "docstring").toOption.getD ""
  let shortName := (j.getObjValAs? String "shortName").toOption.getD ((name.splitOn ".").getLast?.getD name)
  let pkg := (j.getObjValAs? String "package").toOption.getD ""
  let modName := (j.getObjValAs? String "module").toOption.getD ""
  let ns := (j.getObjValAs? String "namespace").toOption.getD ""
  let isProof := (j.getObjValAs? Bool "isProof").toOption.getD (kind == "theorem")
  let parent := (j.getObjValAs? String "parent").toOption
  let sourceFile := (j.getObjValAs? String "sourceFile").toOption.getD ""
  let sourceLine := (j.getObjValAs? Nat "sourceLine").toOption.getD 1
  let source := (j.getObjValAs? String "source").toOption.getD s!"{sourceFile}:{sourceLine}"
  pure { name, shortName, pkg, modName, ns, kind, isProof, parent, signature := sig, docstring := doc, sourceFile, sourceLine, source }

def loadApiIndex (roots : DocsRoots) : IO (Except String (System.FilePath × Array ApiDeclInfo)) := do
  let some aDir := roots.apiDir
    | return .error s!"API docs directory not found (expected {roots.repoRoot / "docs/api"} or runtime/sdk/docs/api; run `bash tools/api-docs/generate.sh` in the repo or upgrade the runtime bundle)"
  let idxPath := aDir / "index.json"
  if !(← idxPath.pathExists) then
    return .error s!"API index not found at {idxPath} (run `bash tools/api-docs/generate.sh` to generate)"
  let raw ← IO.FS.readFile idxPath
  let j ← match Lean.Json.parse raw with
    | .ok v => pure v
    | .error e => return .error s!"failed to parse {idxPath}: {e}"
  let declArr := match j.getObjVal? "declarations" with
    | .ok (.arr arr) => arr
    | _ => #[]
  let decls := declArr.filterMap parseApiDeclJson
  return .ok (idxPath, decls)

private def hasDotSuffix (fullName suffix : String) : Bool :=
  fullName == suffix || fullName.endsWith ("." ++ suffix)

private def rankApiDecls (xs : Array ApiDeclInfo) : Array ApiDeclInfo :=
  xs.qsort fun a b =>
    if a.isProof != b.isProof then !a.isProof
    else if a.name.length != b.name.length then a.name.length < b.name.length
    else Toolchain.byteLt a.name b.name

/-- Match an API declaration by exact name, dot-boundary suffix (e.g. `StyledApp.profile`),
    case-insensitive suffix, or substring fallback. Returns `(matchKind, matches)`. -/
def lookupApiDecls (decls : Array ApiDeclInfo) (query : String) : String × Array ApiDeclInfo := Id.run do
  let q := strTrim query
  if q.isEmpty then return ("none", #[])

  -- Tier 1: exact case-sensitive match
  let exact := decls.filter fun d => d.name == q
  if !exact.isEmpty then return ("exact", rankApiDecls exact)

  -- Tier 2: exact dot-boundary suffix match (e.g. `StyledApp.profile`, `KeyData`, `BatchBounds`)
  let suffix := decls.filter fun d => hasDotSuffix d.name q
  if !suffix.isEmpty then return ("suffix", rankApiDecls suffix)

  -- Tier 3: case-insensitive exact or dot-boundary suffix match
  let qLower := q.toLower
  let ciSuffix := decls.filter fun d => hasDotSuffix d.name.toLower qLower
  if !ciSuffix.isEmpty then return ("case_insensitive_suffix", rankApiDecls ciSuffix)

  -- Tier 4: case-insensitive substring match
  let substr := decls.filter fun d => containsSub d.name.toLower qLower
  if !substr.isEmpty then
    let ranked := rankApiDecls substr
    return ("substring", ranked.extract 0 (Nat.min 12 ranked.size))

  return ("none", #[])

private def apiDeclChildren (allDecls : Array ApiDeclInfo) (parentName : String) : Array ApiDeclInfo :=
  (allDecls.filter fun c => c.parent == some parentName).qsort fun a b =>
    if a.sourceLine != b.sourceLine then a.sourceLine < b.sourceLine
    else Toolchain.byteLt a.shortName b.shortName

private def apiDeclToJson (allDecls : Array ApiDeclInfo) (d : ApiDeclInfo) : Lean.Json :=
  let children := apiDeclChildren allDecls d.name
  let base : List (String × Lean.Json) := [
    ("name", .str d.name),
    ("shortName", .str d.shortName),
    ("package", .str d.pkg),
    ("module", .str d.modName),
    ("namespace", .str d.ns),
    ("kind", .str d.kind),
    ("isProof", .bool d.isProof),
    ("signature", .str d.signature),
    ("docstring", .str d.docstring),
    ("sourceFile", .str d.sourceFile),
    ("sourceLine", .num d.sourceLine),
    ("source", .str d.source)
  ]
  let base := match d.parent with
    | some p => base ++ [("parent", .str p)]
    | none => base
  let base :=
    if children.isEmpty then base
    else
      let chKey := if d.kind == "inductive" then "constructors" else "fields"
      base ++ [(chKey, .arr (children.map fun c =>
        Lean.Json.mkObj [
          ("name", .str c.name),
          ("shortName", .str c.shortName),
          ("kind", .str c.kind),
          ("signature", .str c.signature),
          ("docstring", .str c.docstring),
          ("source", .str c.source)
        ]))]
  Lean.Json.mkObj base

private def formatApiDeclPlain (allDecls : Array ApiDeclInfo) (d : ApiDeclInfo) : String := Id.run do
  let mut lines : Array String := #[]
  let proofTag := if d.isProof then " [proof]" else ""
  lines := lines.push s!"{d.name} ({d.kind}{proofTag})"
  lines := lines.push s!"  Package: {d.pkg}  Module: {d.modName}"
  lines := lines.push s!"  Source:  {d.source}"
  if let some p := d.parent then
    lines := lines.push s!"  Parent:  {p}"
  lines := lines.push ""
  lines := lines.push s!"  {d.kind} {d.name} : {d.signature}"
  if !d.docstring.isEmpty then
    lines := lines.push ""
    for dl in d.docstring.splitOn "\n" do
      lines := lines.push s!"  {dl}"
  let children := apiDeclChildren allDecls d.name
  if !children.isEmpty then
    let hdr := if d.kind == "inductive" then "Constructors" else "Fields"
    lines := lines.push ""
    lines := lines.push s!"  {hdr}:"
    for ch in children do
      let oneSig := " ".intercalate ((ch.signature.splitOn "\n").map strTrim |>.filter (!·.isEmpty))
      if ch.docstring.isEmpty then
        lines := lines.push s!"    - {ch.shortName} : {oneSig} ({ch.source})"
      else
        let oneDoc := " ".intercalate ((ch.docstring.splitOn "\n").map strTrim |>.filter (!·.isEmpty))
        lines := lines.push s!"    - {ch.shortName} : {oneSig}"
        lines := lines.push s!"      {oneDoc}"
  return "\n".intercalate lines.toList

/-! ## CLI Command (`lakeport docs`) -/

def docsUsageText : String :=
  "Offline Lakeport documentation, cookbook, chapter reader, and Lean API reference\n\n" ++
  "Usage:\n" ++
  "  lakeport docs [--json]                            List cookbook slugs, chapters, API packages, and reference docs\n" ++
  "  lakeport docs <slug> [--json]                     Print a cookbook topic, chapter, or API package page\n" ++
  "  lakeport docs search <query...> [--limit N] [--category CAT] [--json]\n" ++
  "                                                    Search all offline docs & SDK references with file:line hits\n" ++
  "  lakeport docs api <Name> [--json]                 Print the Lean API reference entry (exact or suffix match,\n" ++
  "                                                    e.g. `lakeport docs api StyledApp.profile`, `api ScrollData`)\n"

private def padRight (s : String) (width : Nat) : String :=
  if s.length >= width then s ++ "  "
  else s ++ String.ofList (List.replicate (width - s.length) ' ')

private def runListTopics (roots : DocsRoots) (jsonOut : Bool) : IO UInt32 := do
  let topics ← discoverTopics roots
  let cookbook := topics.filter (·.category == "cookbook")
  let chapters := topics.filter (·.category == "chapter")
  let apiPkgs := topics.filter (·.category == "api")
  let refDocs := topics.filter (·.category == "doc")

  if jsonOut then
    let manifestJson ← match roots.manifestPath with
      | some mp =>
        try
          let j ← Toolchain.loadJson mp
          pure j
        catch _ => pure .null
      | none => pure .null
    let out := Lean.Json.mkObj [
      ("mode", .str "list"),
      ("docsRoot", match roots.docsDir with | some d => .str d.toString | none => .null),
      ("chaptersDir", match roots.chaptersDir with | some d => .str d.toString | none => .null),
      ("manifest", manifestJson),
      ("cookbook", .arr (cookbook.map topicToJson)),
      ("chapters", .arr (chapters.map topicToJson)),
      ("api", .arr (apiPkgs.map topicToJson)),
      ("docs", .arr (refDocs.map topicToJson))
    ]
    IO.println (out.pretty 2)
    return 0

  IO.println "Lakeport Offline Documentation"
  IO.println "Usage: lakeport docs <slug> | lakeport docs search <query> | lakeport docs api <Name>"
  IO.println ""

  IO.println "Cookbook topics (`lakeport docs <slug>`):"
  for t in cookbook do
    let status := if t.available then "" else " [not bundled]"
    let desc := if !t.summary.isEmpty then t.summary else t.title
    IO.println s!"  {padRight t.slug 24}{desc}{status}"
  IO.println ""

  if !chapters.isEmpty then
    IO.println "Guide chapters (`lakeport docs <slug>`):"
    for t in chapters do
      let desc := if !t.summary.isEmpty then s!"{t.title} — {t.summary}" else t.title
      IO.println s!"  {padRight t.slug 26}{desc}"
    IO.println ""

  if !apiPkgs.isEmpty then
    IO.println "Generated API reference (`lakeport docs api <Name>` or `lakeport docs <slug>`):"
    for t in apiPkgs do
      IO.println s!"  {padRight t.slug 24}{t.title}"
    IO.println ""

  if !refDocs.isEmpty then
    IO.println "Reference docs (`lakeport docs <slug>`):"
    for t in refDocs do
      IO.println s!"  {padRight t.slug 24}{t.title}"
    IO.println ""

  return 0

private def runShowTopic (roots : DocsRoots) (slugQuery : String) (jsonOut : Bool) : IO UInt32 := do
  let topics ← discoverTopics roots
  let allSlugs := topics.map (·.slug)
  let availSlugs := (topics.filter (·.available)).map (·.slug)
  match findTopic topics slugQuery with
  | some t =>
    match t.path with
    | some fp =>
      if !(← fp.pathExists) then
        let near := rankNearMatches slugQuery availSlugs 5
        if jsonOut then
          IO.println ((Lean.Json.mkObj [
            ("mode", .str "error"),
            ("error", .str s!"topic '{t.slug}' file is missing: {fp}"),
            ("slug", .str slugQuery),
            ("nearMatches", .arr (near.map .str))
          ]).pretty 2)
        else
          IO.eprintln s!"lakeport docs: topic '{t.slug}' file is missing ({fp})."
          if !near.isEmpty then
            IO.eprintln s!"Near matches: {", ".intercalate near.toList}"
        return 1
      let raw ← IO.FS.readFile fp
      let (_, _, body) := parseFrontmatter raw
      if jsonOut then
        IO.println ((Lean.Json.mkObj [
          ("mode", .str "topic"),
          ("slug", .str t.slug),
          ("category", .str t.category),
          ("title", .str t.title),
          ("summary", .str t.summary),
          ("path", .str fp.toString),
          ("relPath", .str t.relPath),
          ("content", .str body)
        ]).pretty 2)
      else
        IO.println body
      return 0
    | none =>
      let near := rankNearMatches slugQuery availSlugs 5
      let msg := s!"topic '{t.slug}' is a known {t.category} slug, but its page ({t.relPath}) is not installed in this docs bundle"
      if jsonOut then
        IO.println ((Lean.Json.mkObj [
          ("mode", .str "error"),
          ("error", .str msg),
          ("slug", .str slugQuery),
          ("available", .bool false),
          ("expectedPath", .str t.relPath),
          ("nearMatches", .arr (near.map .str))
        ]).pretty 2)
      else
        IO.eprintln s!"lakeport docs: {msg}."
        if !near.isEmpty then
          IO.eprintln s!"Available near matches: {", ".intercalate near.toList}"
        IO.eprintln "Try `lakeport docs search <query>` or `lakeport docs api <Name>`."
      return 1
  | none =>
    let near := rankNearMatches slugQuery allSlugs 6
    let msg := s!"unknown topic '{slugQuery}'"
    if jsonOut then
      IO.println ((Lean.Json.mkObj [
        ("mode", .str "error"),
        ("error", .str msg),
        ("slug", .str slugQuery),
        ("nearMatches", .arr (near.map .str))
      ]).pretty 2)
    else
      IO.eprintln s!"lakeport docs: {msg}."
      if !near.isEmpty then
        IO.eprintln s!"Near matches: {", ".intercalate near.toList}"
      IO.eprintln "Run `lakeport docs` to list all topics, `lakeport docs search <query>` to search, or `lakeport docs api <Name>` for Lean declarations."
    return 1

private def runSearchCmd (query : String) (categoryOpt : Option String) (limit : Nat) (jsonOut : Bool) : IO UInt32 := do
  if (strTrim query).isEmpty then
    IO.eprintln "lakeport docs search: missing <query>"
    return 2
  match ← queryDocs (some query) none categoryOpt limit 12000 with
  | .error e =>
    if jsonOut then
      IO.println ((Lean.Json.mkObj [("mode", .str "error"), ("error", .str e)]).pretty 2)
    else
      IO.eprintln s!"lakeport docs search: {e}"
    return 1
  | .ok j =>
    if jsonOut then
      IO.println (j.pretty 2)
      return 0
    let total := (j.getObjValAs? Nat "totalMatches").toOption.getD 0
    let results := match j.getObjVal? "results" with
      | .ok (.arr arr) => arr
      | _ => #[]
    if results.isEmpty then
      IO.println s!"No matches for '{query}'."
      return 0
    IO.println s!"Search results for '{query}' ({results.size} of {total} matches):"
    IO.println ""
    for r in results do
      let rel := (r.getObjValAs? String "relPath").toOption.getD ""
      let line := (r.getObjValAs? Nat "line").toOption.getD 1
      let cat := (r.getObjValAs? String "category").toOption.getD ""
      let head := (r.getObjValAs? String "sectionHeading").toOption.getD ""
      let sc := (r.getObjValAs? Nat "score").toOption.getD 0
      let ex := (r.getObjValAs? String "excerpt").toOption.getD ""
      IO.println s!"{rel}:{line}  [{cat}] {head} (score {sc})"
      let exLines := (ex.splitOn "\n").take 6
      for el in exLines do
        IO.println s!"  {el}"
      IO.println ""
    return 0

private def runApiCmd (roots : DocsRoots) (nameQuery : String) (jsonOut : Bool) : IO UInt32 := do
  if (strTrim nameQuery).isEmpty then
    IO.eprintln "lakeport docs api: missing <Name>"
    return 2
  match ← loadApiIndex roots with
  | .error e =>
    if jsonOut then
      IO.println ((Lean.Json.mkObj [("mode", .str "error"), ("error", .str e)]).pretty 2)
    else
      IO.eprintln s!"lakeport docs api: {e}"
    return 1
  | .ok (idxPath, decls) =>
    let (matchKind, found) := lookupApiDecls decls nameQuery
    if found.isEmpty then
      let allNames := decls.map (·.name)
      let near := rankNearMatches nameQuery allNames 8
      let msg := s!"API declaration '{nameQuery}' not found"
      if jsonOut then
        IO.println ((Lean.Json.mkObj [
          ("mode", .str "error"),
          ("error", .str msg),
          ("query", .str nameQuery),
          ("indexPath", .str idxPath.toString),
          ("nearMatches", .arr (near.map .str))
        ]).pretty 2)
      else
        IO.eprintln s!"lakeport docs api: {msg}."
        if !near.isEmpty then
          IO.eprintln s!"Near matches: {", ".intercalate near.toList}"
        IO.eprintln "Try `lakeport docs search <query>` or `lakeport docs` to list API packages."
      return 1
    if jsonOut then
      IO.println ((Lean.Json.mkObj [
        ("mode", .str "api"),
        ("query", .str nameQuery),
        ("matchKind", .str matchKind),
        ("indexPath", .str idxPath.toString),
        ("count", .num found.size),
        ("matches", .arr (found.map (apiDeclToJson decls)))
      ]).pretty 2)
      return 0
    for i in [0:found.size] do
      if i > 0 then
        IO.println "\n------------------------------------------------------------\n"
      IO.println (formatApiDeclPlain decls found[i]!)
    return 0

/-- Entry point for `lakeport docs ...`. -/
def runDocsCmd (args : List String) : IO UInt32 := do
  let mut jsonOut := false
  let mut limit : Nat := 10
  let mut categoryOpt : Option String := none
  let mut positional : Array String := #[]
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      IO.println docsUsageText
      return 0
    | "--json" :: tl =>
      jsonOut := true
      rest := tl
    | "--limit" :: v :: tl =>
      match v.toNat? with
      | some n => limit := n; rest := tl
      | none =>
        IO.eprintln s!"lakeport docs: invalid --limit '{v}'"
        return 2
    | "--category" :: v :: tl =>
      categoryOpt := some v
      rest := tl
    | hd :: tl =>
      if hd.startsWith "--limit=" then
        match (strDrop hd 8).toNat? with
        | some n => limit := n; rest := tl
        | none =>
          IO.eprintln s!"lakeport docs: invalid {hd}"
          return 2
      else if hd.startsWith "--category=" then
        categoryOpt := some (strDrop hd 11)
        rest := tl
      else if hd.startsWith "-" then
        IO.eprintln s!"lakeport docs: unknown option '{hd}'"
        IO.eprintln docsUsageText
        return 2
      else
        positional := positional.push hd
        rest := tl
    | [] => break

  let roots ← resolveDocsRoots
  match positional.toList with
  | [] => runListTopics roots jsonOut
  | "list" :: [] => runListTopics roots jsonOut
  | "search" :: queryParts =>
    let q := " ".intercalate queryParts
    runSearchCmd q categoryOpt limit jsonOut
  | "api" :: nameParts =>
    let q := " ".intercalate nameParts
    runApiCmd roots q jsonOut
  | [slug] =>
    runShowTopic roots slug jsonOut
  | slug :: extra =>
    IO.eprintln s!"lakeport docs: unexpected extra argument(s) after '{slug}': {" ".intercalate extra}"
    IO.eprintln "For multi-word search, use: lakeport docs search <query>"
    return 2

end LakeportCli.Mcp.Docs
