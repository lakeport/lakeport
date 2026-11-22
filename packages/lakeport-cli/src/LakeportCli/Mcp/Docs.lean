import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project

/-!
# `LakeportCli.Mcp.Docs` — Offline Documentation & SDK Reference Search (`lakeport_docs`)

Indexes and searches Lakeport's authoritative local documentation (`README.md`, `AGENTS.md`,
`docs/*.md`, `docs/mcp.md`, `docs/research/*.md`, `docs/implementation/*.md`, `packages/*/README.md`)
as well as SDK module references (`lakeport-style`, `lakeport-router`, `lakeport-effects`,
`lakeport-json`, `lakeport-xml`) completely
offline without requiring a running `lakeport dev` server.
-/
namespace LakeportCli.Mcp.Docs

private def containsSub (s sub : String) : Bool :=
  !sub.isEmpty && (s.splitOn sub).length > 1

private def countSubOccurrences (hay needle : String) : Nat :=
  if needle.isEmpty then 0 else (hay.splitOn needle).length - 1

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

private def relRepoPath (p : System.FilePath) : String :=
  let root := Toolchain.repoDir.toString ++ "/"
  let s := p.toString
  if s.startsWith root then strDrop s root.length else s

/-- Split a Markdown document into heading-delimited `DocSection` chunks with 1-based line numbers. -/
private def parseMarkdownSections (fp : System.FilePath) (category : String)
    (priorityBoost : Nat) (raw : String) : Array DocSection := Id.run do
  let absStr := fp.toString
  let relStr := relRepoPath fp
  let lines := (raw.splitOn "\n").toArray
  let mut docTitle := fp.fileName.getD relStr
  for l in lines do
    let t := strTrim l
    if t.startsWith "# " then
      docTitle := strTrim (strDrop t 2)
      break

  let mut sections : Array DocSection := #[]
  let mut curHeading := docTitle
  let mut curStartLine : Nat := 1
  let mut curLines : Array String := #[]

  for idx in [0:lines.size] do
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
private def parseSdkLeanReference (fp : System.FilePath) (pkgName : String) (raw : String) :
    Array DocSection := Id.run do
  let absStr := fp.toString
  let relStr := relRepoPath fp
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

/-- Collect all local Markdown docs and SDK Lean API reference modules across the repository. -/
def loadCorpus (categoryFilter : Option String := none) : IO (Array DocEntry × Array DocSection) := do
  let repo := Toolchain.repoDir
  let mut candidates : Array (System.FilePath × String × Nat) := #[]

  -- 1. Root overview & governance docs
  for fn in #["README.md", "AGENTS.md"] do
    let p := repo / fn
    if ← p.pathExists then
      candidates := candidates.push (p, "overview", 10)

  -- 2. Top-level `docs/*.md` (architecture, roadmap, mcp, etc.)
  let docsDir := repo / "docs"
  if ← docsDir.pathExists then
    for e in (← docsDir.readDir) do
      if e.fileName.endsWith ".md" then
        let cat := if e.fileName == "mcp.md" then "mcp" else "architecture"
        candidates := candidates.push (e.path, cat, 12)

  -- 3. `docs/research/*.md`
  let resDir := docsDir / "research"
  if ← resDir.pathExists then
    for e in (← resDir.readDir) do
      if e.fileName.endsWith ".md" then
        candidates := candidates.push (e.path, "research", 7)

  -- 4. Package READMEs (`packages/*/README.md`)
  let pkgsDir := repo / "packages"
  if ← pkgsDir.pathExists then
    for pe in (← pkgsDir.readDir) do
      if ← pe.path.isDir then
        for docFn in #["README.md", "SPEC.md", "INTERFACE.md"] do
          let rfp := pe.path / docFn
          if ← rfp.pathExists then
            let cat := if pe.fileName == "lakeport-cli" then "cli" else "sdk"
            candidates := candidates.push (rfp, cat, 10)

  -- 5. Recent `docs/implementation/13*.md` & `14*.md` & `README.md` (authoritative TSX, CSS, HMR, Effects, SSG, Release specs)
  let implDir := docsDir / "implementation"
  if ← implDir.pathExists then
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

  candidates := candidates.qsort fun (a, _, _) (b, _, _) => Toolchain.byteLt a.toString b.toString

  let mut docEntries : Array DocEntry := #[]
  let mut allSections : Array DocSection := #[]

  for (fp, cat, boost) in candidates do
    if let some cf := categoryFilter then
      if cf != cat then continue
    let raw ← try IO.FS.readFile fp catch _ => pure ""
    if raw.isEmpty then continue
    let secs := parseMarkdownSections fp cat boost raw
    let title := secs[0]?.map (·.docTitle) |>.getD (fp.fileName.getD "")
    docEntries := docEntries.push {
      absPath := fp.toString
      relPath := relRepoPath fp
      category := cat
      title
      sectionCount := secs.size
      bytes := raw.utf8ByteSize
    }
    allSections := allSections ++ secs

  -- 6. SDK `.lean` public contract & theorem references (`lakeport-style`, `lakeport-router`, `lakeport-effects`)
  let includeSdk := match categoryFilter with
    | none => true
    | some c => c == "sdk"
  if includeSdk then
    for sdkRoot in Toolchain.sdkPackages do
      let pkgName := sdkRoot.fileName.getD "sdk"
      let leanFiles ← collectLeanFilesIn sdkRoot
      for lfp in leanFiles do
        let raw ← try IO.FS.readFile lfp catch _ => pure ""
        if raw.isEmpty then continue
        let secs := parseSdkLeanReference lfp pkgName raw
        docEntries := docEntries.push {
          absPath := lfp.toString
          relPath := relRepoPath lfp
          category := "sdk"
          title := secs[0]?.map (·.docTitle) |>.getD pkgName
          sectionCount := secs.size
          bytes := raw.utf8ByteSize
        }
        allSections := allSections ++ secs

  return (docEntries, allSections)

/--Tokenize a search query into lowercase non-empty keywords. -/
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

/-- Read a specific documentation file inside `Toolchain.repoDir` (with path-traversal protection). -/
def readDocByPath (requestedPath : String) (maxChars : Nat := 12000) : IO (Except String Lean.Json) := do
  let reqTrim := strTrim requestedPath
  let cand :=
    if (System.FilePath.mk reqTrim).isAbsolute then System.FilePath.mk reqTrim
    else Toolchain.repoDir / reqTrim
  if !(← cand.pathExists) || (← cand.isDir) then
    return .error s!"documentation file not found: '{reqTrim}'"
  let realRepo ← IO.FS.realPath Toolchain.repoDir
  let realTarget ← IO.FS.realPath cand
  let repoPrefix := if realRepo.toString.endsWith "/" then realRepo.toString else realRepo.toString ++ "/"
  if !realTarget.toString.startsWith repoPrefix then
    return .error s!"refusing to read path outside Lakeport repository: '{reqTrim}'"
  let raw ← IO.FS.readFile realTarget
  let secs := parseMarkdownSections realTarget "document" 0 raw
  let truncated := raw.length > maxChars
  let content := if truncated then strTake raw maxChars ++ "\n\n… [truncated; narrow with query or increase maxChars]" else raw
  return .ok <| Lean.Json.mkObj [
    ("mode", .str "read"),
    ("path", .str realTarget.toString),
    ("relPath", .str (relRepoPath realTarget)),
    ("totalChars", .num raw.length),
    ("truncated", .bool truncated),
    ("sections", .arr (secs.map fun s =>
      Lean.Json.mkObj [("heading", .str s.heading), ("line", .num s.line)])),
    ("content", .str content)
  ]

/-- Execute `lakeport_docs`:
    1. If `path` is provided, reads that specific local doc/SDK file with section table-of-contents.
    2. If `query` is provided, runs ranked multi-keyword search across all docs + SDK modules.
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
      e.category == "overview" || e.category == "architecture" || e.category == "mcp" ||
      e.category == "sdk" || e.category == "cli"
    return .ok <| Lean.Json.mkObj [
      ("mode", .str "catalog"),
      ("repoRoot", .str Toolchain.repoDir.toString),
      ("totalIndexedFiles", .num entries.size),
      ("totalIndexedSections", .num sections.size),
      ("categories", .arr (#["overview", "architecture", "mcp", "sdk", "cli", "research", "implementation"].map .str)),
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

end LakeportCli.Mcp.Docs
