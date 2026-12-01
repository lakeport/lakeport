import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.LpTsx
import LakeportCli.Build

/-!
# `LakeportCli.Reachability` — Elaborator-Backed Dead-Code, Proof-Anchor & Contract-Retirement Analysis

Consumes Lean 4 `.ilean` reference & declaration graphs emitted during `lakeport check` / `lakeport dev`
together with `.lp` source maps (`.lakeport/gen*/<Mod>.lean.map.json`) to provide cross-module
reachability and dead-code diagnostics (`eslint`/`oxlint`-style unused-declaration analysis for Lean + `.lp`):

1. **Runtime Reachability** rooted at `LakeportAppRoot` (or `[lakeport].entry` when no root wrapper exists),
   resolving inductive constructors/structure projections to parent types, activating typeclass instances
   when their subject types are reachable, and conditionally activating top-level attribute theorems
   (`attribute [csimp] ...`) only when their computational subject is live.
2. **Proof & Spec Layer Separation**:
   - `unreachableDeclarations`: computational/spec declarations unreferenced by *both* the app runtime
     and all `theorem`/`Lawful*` proofs (100% dead code).
   - `proofAnchoredDeclarations`: computational declarations in non-proof modules that are unreachable
     from the app runtime and kept alive *solely* by `theorem`s (e.g., a retired wire format `LP1` or
     contract version `V1` whose `*Laws` proofs have not yet been removed), paired with the exact
     `anchoringTheorems` and line counts.
   - `orphanedTheorems`: theorems that depend on runtime-unreachable computational declarations.
   - `unreachableModules`: non-proof project modules outside the runtime link closure.
3. **What-If Retirement Impact (`excludeSymbols` / `excludeModules`)**:
   Computes both baseline and post-exclusion reachability on the in-memory graph to preview exact
   cascading removable declarations, orphaned theorems, and removable line counts before editing files.
-/
namespace LakeportCli.Reachability

structure ReachabilityOptions where
  target : String := "web"
  ensureCompiled : Bool := false
  includeDeps : Bool := false
  excludeSymbols : Array String := #[]
  excludeModules : Array String := #[]
  deriving Repr, Inhabited

structure DeclInfo where
  key : String
  module : String
  package : String
  fullName : String
  name : String
  kind : String       -- "def" | "abbrev" | "inductive" | "structure" | "class" | "instance" | "theorem" | "spec" | "axiom"
  role : String       -- "root" | "runtime" | "instance" | "theorem" | "spec"
  file : String
  relFile : String
  origin : String     -- "lp" | "lean"
  line : Nat          -- 1-based name line
  col : Nat           -- 1-based name col
  startLine : Nat     -- 1-based declaration start line
  endLine : Nat       -- 1-based declaration end line
  lineCount : Nat
  inScope : Bool
  deriving Repr, Inhabited

private structure ModuleGraphData where
  mod : Module
  isSdk : Bool
  inScope : Bool
  directImports : Array String
  decls : Array DeclInfo
  rawRefs : Array (String × String × Option String) -- (targetMod, targetName, callerDeclName?)

private structure PassResult where
  runtimeReachable : Std.HashSet String
  proofSeededReachable : Std.HashSet String
  unreachableDecls : Array DeclInfo
  proofAnchoredDecls : Array (DeclInfo × Array DeclInfo)
  orphanedTheorems : Array (DeclInfo × Array String)
  excludedDecls : Array DeclInfo

private def containsSub (s sub : String) : Bool :=
  !sub.isEmpty && (s.splitOn sub).length > 1

private def relToRoot (root target : System.FilePath) : String :=
  let rNorm := Toolchain.normSlashes root.toString
  let r := if rNorm.endsWith "/" then rNorm else rNorm ++ "/"
  let t := Toolchain.normSlashes target.toString
  if (Toolchain.normPathForCompare t).startsWith (Toolchain.normPathForCompare r) then strDrop t r.length else t

private def isSubpathOrEq (root candidate : System.FilePath) : Bool :=
  let rStr := Toolchain.normPathForCompare root.toString
  let cStr := Toolchain.normPathForCompare candidate.toString
  if cStr == rStr then true
  else
    let pfx := if rStr.endsWith "/" then rStr else rStr ++ "/"
    cStr.startsWith pfx

/-- Line- and column-preserving comment & string literal masker. -/
private def maskSource (src : String) : String := Id.run do
  let cs := src.toList.toArray
  let n := cs.size
  let mut out : Array Char := Array.mkEmpty n
  let mut i : Nat := 0
  while i < n do
    let c := cs[i]!
    if c == '-' && i + 1 < n && cs[i + 1]! == '-' then
      while i < n && cs[i]! != '\n' do
        out := out.push ' '
        i := i + 1
      continue
    if c == '/' && i + 1 < n && cs[i + 1]! == '-' then
      let mut depth : Nat := 1
      out := out.push ' '; out := out.push ' '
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
    if c == '\'' && i + 2 < n && (cs[i + 2]! == '\'' || (cs[i + 1]! == '\\' && i + 3 < n && cs[i + 3]! == '\'')) then
      let len := if cs[i + 1]! == '\\' then 4 else 3
      for _ in [0:len] do out := out.push ' '
      i := i + len
      continue
    out := out.push c
    i := i + 1
  return String.ofList out.toList

/-- Strip `_private.<Mod>.0.` prefix for user-readable symbol names. -/
private def cleanDisplayName (fullName : String) : String :=
  if !fullName.startsWith "_private." then fullName
  else
    let parts := fullName.splitOn ".0."
    if parts.length >= 2 then ".0.".intercalate parts.tail!
    else fullName

private def lastDotSegment (s : String) : String :=
  let parts := s.splitOn "."
  parts.getLastD s

/-- Strip leading `@[...]` attributes and declaration modifiers (`private`, `protected`, `partial`, etc.). -/
private partial def stripDeclModifiers (s0 : String) : String := Id.run do
  let mut s := strTrimStart s0
  while s.startsWith "@[" do
    let cs := s.toList.toArray
    let mut depth : Nat := 0
    let mut idx : Nat := 0
    while idx < cs.size do
      if cs[idx]! == '[' then depth := depth + 1
      else if cs[idx]! == ']' then
        depth := depth - 1
        if depth == 0 then
          idx := idx + 1
          break
      idx := idx + 1
    s := strTrimStart (strDrop s idx)
  let mut changed := true
  while changed do
    changed := false
    for m in #["private ", "protected ", "partial ", "unsafe ", "noncomputable ", "scoped ", "local "] do
      if s.startsWith m then
        s := strTrimStart (strDrop s m.length)
        changed := true
  return s

/-- True if a `def`/`abbrev` signature before `:=`/`where` has return type `: Prop`. -/
private def hasPropReturnType (hdr : String) : Bool :=
  let beforeBody := ((hdr.splitOn ":=").head?.getD hdr)
  let beforeWhere := ((beforeBody.splitOn " where").head?.getD beforeBody)
  let trimmed := strTrim beforeWhere
  if !trimmed.endsWith "Prop" then false
  else
    let prefixLen := trimmed.length - 4
    let beforeProp := strTrimEnd (strTake trimmed prefixLen)
    beforeProp.endsWith ":" || beforeProp.endsWith "→" || beforeProp.endsWith "->"

/-- Classify `(kind, baseRole)` of a declaration using its masked source span and name. -/
private def classifyDeclHeader (maskedLines : Array String) (startLine endLine : Nat)
    (displayName : String) : String × String := Id.run do
  let mut hdrParts : Array String := #[]
  let lo := if startLine > 0 then startLine - 1 else 0
  let hi := Nat.min endLine maskedLines.size
  for idx in [lo:hi] do
    let ln := strTrim maskedLines[idx]!
    if !ln.isEmpty then
      hdrParts := hdrParts.push ln
      if hdrParts.size >= 6 || containsSub ln ":=" || ln.endsWith "where" then
        break
  let hdr := stripDeclModifiers (" ".intercalate hdrParts.toList)
  let lastSeg := lastDotSegment displayName
  if hdr.startsWith "theorem " || hdr.startsWith "lemma " then
    return ("theorem", "theorem")
  if hdr.startsWith "instance " || hdr.startsWith "instance:" || hdr.startsWith "instance[" || hdr.startsWith "instance(" then
    let isLawful := containsSub hdr "Lawful" || containsSub displayName "Lawful"
    return ("instance", if isLawful then "theorem" else "instance")
  if hdr.startsWith "axiom " then
    return ("axiom", "runtime")
  if hdr.startsWith "inductive " then
    return ("inductive", "runtime")
  if hdr.startsWith "structure " then
    return ("structure", "runtime")
  if hdr.startsWith "class " then
    let isLawful := containsSub displayName "Lawful"
    return ("class", if isLawful then "spec" else "runtime")
  if hdr.startsWith "abbrev " then
    if hasPropReturnType hdr then return ("spec", "spec")
    return ("abbrev", "runtime")
  if hdr.startsWith "def " || hdr.startsWith "opaque " then
    if hasPropReturnType hdr then return ("spec", "spec")
    if lastSeg.startsWith "inst" then
      let isLawful := containsSub displayName "Lawful"
      return ("instance", if isLawful then "theorem" else "instance")
    return ("def", "runtime")
  if lastSeg.startsWith "inst" then
    let isLawful := containsSub displayName "Lawful"
    return ("instance", if isLawful then "theorem" else "instance")
  return ("def", "runtime")

private def isProofModuleName (modName : String) : Bool :=
  let seg := lastDotSegment modName
  seg.endsWith "Laws" || seg.endsWith "Spec" || seg.endsWith "Specs" ||
  seg.endsWith "Proof" || seg.endsWith "Proofs" || seg.endsWith "Theorem" ||
  seg.endsWith "Theorems" || seg.endsWith "Lemma" || seg.endsWith "Lemmas"

/-- Generate dotted prefixes from longest (`a.b.c`) to shortest (`a`) for constructor/projection resolution. -/
private def dottedPrefixesDesc (name : String) : Array String := Id.run do
  let parts := (name.splitOn ".").toArray
  let mut out : Array String := #[]
  let mut k := parts.size
  while k > 0 do
    out := out.push (".".intercalate (parts.extract 0 k).toList)
    k := k - 1
  return out

private def resolveDeclKey? (declMap : Std.HashMap String DeclInfo) (modName symName : String) : Option String := Id.run do
  let direct := s!"{modName}::{symName}"
  if declMap.contains direct then return some direct
  for cand in dottedPrefixesDesc symName do
    let k := s!"{modName}::{cand}"
    if declMap.contains k then return some k
  return none

private def matchesSymbolExclusion (d : DeclInfo) (exSyms : Array String) : Bool :=
  exSyms.any fun pat =>
    let p := strTrim pat
    !p.isEmpty && (
      d.name == p || d.fullName == p ||
      d.name.startsWith (p ++ ".") || d.fullName.startsWith (p ++ ".") ||
      s!"{d.module}.{d.name}" == p
    )

private def isExcludedDecl (d : DeclInfo) (exMods exSyms : Array String) : Bool :=
  exMods.contains d.module || matchesSymbolExclusion d exSyms

/-- Parse a single `.ilean` file into `(directImports, decls, rawRefs)`. -/
private def loadModuleIlean (absRoot : System.FilePath) (genDir : System.FilePath)
    (ileanPath : System.FilePath) (mod : Module) (isSdk inScope : Bool) :
    IO (Option ModuleGraphData) := do
  if !(← ileanPath.pathExists) then
    return none
  let rawJson ← try IO.FS.readFile ileanPath catch _ => pure ""
  if rawJson.isEmpty then return none
  let j ← match Lean.Json.parse rawJson with
    | .ok v => pure v
    | .error _ => return none

  -- 1. Direct imports
  let mut directImports : Array String := #[]
  if let .ok (.arr imps) := j.getObjVal? "directImports" then
    for item in imps do
      match item with
      | .arr xs =>
        if let some (Lean.Json.str mName) := (xs[0]? : Option Lean.Json) then
          directImports := directImports.push mName
      | .str mName =>
        directImports := directImports.push mName
      | _ => pure ()

  -- 2. Source lines & `.lp` source map (only needed for non-SDK modules)
  let mut segsOpt : Option (Array Segment) := none
  let mut maskedLines : Array String := #[]
  if !isSdk && mod.kind != "root" then
    let srcRaw ← try IO.FS.readFile mod.source catch _ => pure ""
    if !srcRaw.isEmpty then
      maskedLines := ((maskSource srcRaw).splitOn "\n").toArray
    if mod.kind == "lp" then
      let mapFp := genDir / (mod.rel ++ ".lean.map.json")
      if ← mapFp.pathExists then
        segsOpt ← try some <$> LpTsx.readMap mapFp catch _ => pure none

  let relFile := if mod.kind == "root" then ".lakeport/LakeportAppRoot.lean" else relToRoot absRoot mod.source
  let origin := if mod.kind == "lp" then "lp" else "lean"

  -- 3. Declarations
  let mut decls : Array DeclInfo := #[]
  if let .ok declObj := j.getObjVal? "decls" then
    for (fullName, spanVal) in jsonObjToArray declObj do
      let .arr sp := spanVal | continue
      if sp.size < 6 then continue
      let some sL0 := (sp[0]!.getNat?).toOption | continue
      let some sC0 := (sp[1]!.getNat?).toOption | continue
      let some eL0 := (sp[2]!.getNat?).toOption | continue
      let some eC0 := (sp[3]!.getNat?).toOption | continue
      let some nL0 := (sp[4]!.getNat?).toOption | continue
      let some nC0 := (sp[5]!.getNat?).toOption | continue

      -- Skip synthetic `.lp` hoisted NodeStyles & generated CSS class bindings emitted on the last import header line
      if containsSub fullName "._lp_ns_" then continue
      if mod.kind == "lp" && fullName.startsWith "_private." && containsSub fullName "Css." then
        continue

      let (startLine, endLine, nameLine, nameCol) :=
        match segsOpt with
        | some segs =>
          let (sl, _) := LpTsx.mapPosition0 segs (sL0 + 1) sC0
          let (elRaw, _) := LpTsx.mapPosition0 segs (eL0 + 1) eC0
          let (nl, nc) := LpTsx.mapPosition0 segs (nL0 + 1) nC0
          let el := Nat.max sl elRaw
          let nlFixed := if nl < sl then sl else if nl > el then el else nl
          (sl, el, nlFixed, nc)
        | none =>
          let sl := sL0 + 1
          let el := Nat.max sl (eL0 + 1)
          (sl, el, nL0 + 1, nC0 + 1)

      let dispName := cleanDisplayName fullName
      let (dkind, drole) :=
        if mod.kind == "root" || mod.name == Build.rootModuleName then ("def", "root")
        else if isSdk then ("def", "runtime")
        else classifyDeclHeader maskedLines startLine endLine dispName

      decls := decls.push {
        key := s!"{mod.name}::{fullName}"
        module := mod.name
        package := mod.pkgName
        fullName
        name := dispName
        kind := dkind
        role := drole
        file := mod.source.toString
        relFile
        origin
        line := nameLine
        col := nameCol
        startLine
        endLine
        lineCount := (endLine - startLine) + 1
        inScope
      }

  -- 4. Constant references (`{"c":{"m":...,"n":...}}`)
  let mut rawRefs : Array (String × String × Option String) := #[]
  if !isSdk then
    if let .ok refsObj := j.getObjVal? "references" then
      for (refKeyStr, refBody) in jsonObjToArray refsObj do
        if !refKeyStr.startsWith "{\"c\":" then continue
        let .ok rkJson := Lean.Json.parse refKeyStr | continue
        let .ok cObj := rkJson.getObjVal? "c" | continue
        let .ok tMod := cObj.getObjValAs? String "m" | continue
        let .ok tName := cObj.getObjValAs? String "n" | continue
        if let .ok (.arr usages) := refBody.getObjVal? "usages" then
          for u in usages do
            if let .arr uItems := u then
              let callerOpt : Option String :=
                if uItems.size >= 5 then
                  match uItems[4]! with
                  | .str c => some c
                  | _ => none
                else none
              rawRefs := rawRefs.push (tMod, tName, callerOpt)

  return some { mod, isSdk, inScope, directImports, decls, rawRefs }

private def bfsReachable (seeds : Array String) (outEdges : Std.HashMap String (Array String))
    (excluded : Std.HashSet String) : Std.HashSet String := Id.run do
  let mut visited : Std.HashSet String := {}
  let mut queue : Array String := #[]
  for s in seeds do
    if !excluded.contains s && !visited.contains s then
      visited := visited.insert s
      queue := queue.push s
  let mut cursor : Nat := 0
  while cursor < queue.size do
    let u := queue[cursor]!
    cursor := cursor + 1
    for v in outEdges.getD u #[] do
      if !excluded.contains v && !visited.contains v then
        visited := visited.insert v
        queue := queue.push v
  return visited

/-- Execute one reachability pass over the resolved declaration graph with optional exclusions. -/
private def runGraphPass (allDecls : Array DeclInfo) (declMap : Std.HashMap String DeclInfo)
    (outEdges : Std.HashMap String (Array String))
    (topAttrRefs : Std.HashMap String (Array String))
    (runtimeModSet : Std.HashSet String)
    (entryModOpt : Option String)
    (exMods exSyms : Array String) : PassResult := Id.run do
  let mut excluded : Std.HashSet String := {}
  let mut excludedDecls : Array DeclInfo := #[]
  for d in allDecls do
    if isExcludedDecl d exMods exSyms then
      excluded := excluded.insert d.key
      if d.inScope && d.role != "root" then
        excludedDecls := excludedDecls.push d

  -- 1. Seed runtime roots (`LakeportAppRoot` declarations, or `entry` declarations if no root wrapper)
  let mut rootSeeds : Array String := #[]
  for d in allDecls do
    if d.role == "root" && !excluded.contains d.key then
      rootSeeds := rootSeeds.push d.key
  if rootSeeds.isEmpty then
    if let some em := entryModOpt then
      for d in allDecls do
        if d.module == em && (d.role == "runtime" || d.role == "instance") && !excluded.contains d.key then
          rootSeeds := rootSeeds.push d.key

  let mut rtReach := bfsReachable rootSeeds outEdges excluded

  -- 2. Fixed-point activation for typeclass instances & conditional top-level attribute theorems (`@[csimp]`)
  let mut changed := true
  while changed do
    changed := false
    let mut newSeeds : Array String := #[]

    for d in allDecls do
      if excluded.contains d.key || rtReach.contains d.key then continue
      if d.role == "instance" && runtimeModSet.contains d.module && !exMods.contains d.module then
        let deps := outEdges.getD d.key #[]
        let rtDeps := deps.filter fun k =>
          match declMap.get? k with
          | some td => td.role == "runtime"
          | none => false
        let allRtDepsLive := rtDeps.all fun k => rtReach.contains k
        if allRtDepsLive then
          newSeeds := newSeeds.push d.key

    for mName in runtimeModSet.toArray do
      if exMods.contains mName then continue
      for tKey in topAttrRefs.getD mName #[] do
        if excluded.contains tKey || rtReach.contains tKey then continue
        let deps := outEdges.getD tKey #[]
        let hasLiveRtSubject := deps.any fun k =>
          match declMap.get? k with
          | some td => td.role == "runtime" && rtReach.contains k
          | none => false
        if hasLiveRtSubject then
          newSeeds := newSeeds.push tKey

    if !newSeeds.isEmpty then
      let expanded := bfsReachable (rtReach.toArray ++ newSeeds) outEdges excluded
      if expanded.size > rtReach.size then
        rtReach := expanded
        changed := true

  -- 3. Proof-seeded reachability (from every non-excluded `theorem` / `Lawful*` instance)
  let mut thmDecls : Array DeclInfo := #[]
  let mut thmSeeds : Array String := #[]
  for d in allDecls do
    if !excluded.contains d.key && d.role == "theorem" then
      thmDecls := thmDecls.push d
      thmSeeds := thmSeeds.push d.key

  let proofReach := bfsReachable thmSeeds outEdges excluded

  -- Precompute per-theorem full dependency cone (including excluded targets so what-if simulations catch theorems broken by exclusions)
  let mut thmReachMap : Std.HashMap String (Std.HashSet String) := {}
  for td in thmDecls do
    thmReachMap := thmReachMap.insert td.key (bfsReachable #[td.key] outEdges {})

  -- 4. Partition in-scope declarations
  let mut unreachableDecls : Array DeclInfo := #[]
  let mut proofAnchoredDecls : Array (DeclInfo × Array DeclInfo) := #[]
  let mut deadRuntimeKeys : Std.HashSet String := {}

  for d in allDecls do
    if excluded.contains d.key || !d.inScope || d.role == "root" then continue
    if d.role == "runtime" then
      if !rtReach.contains d.key then
        deadRuntimeKeys := deadRuntimeKeys.insert d.key
        if proofReach.contains d.key then
          let anchors := thmDecls.filter fun td =>
            td.inScope && (thmReachMap.getD td.key {}).contains d.key
          if anchors.isEmpty then
            unreachableDecls := unreachableDecls.push d
          else
            proofAnchoredDecls := proofAnchoredDecls.push (d, anchors)
        else
          unreachableDecls := unreachableDecls.push d
    else if d.role == "spec" then
      if !rtReach.contains d.key && !proofReach.contains d.key then
        unreachableDecls := unreachableDecls.push d

  -- Mark all runtime-unreachable (and explicitly excluded) runtime declarations so theorems referencing them are flagged as orphaned
  for d in allDecls do
    if d.role == "runtime" && !rtReach.contains d.key then
      deadRuntimeKeys := deadRuntimeKeys.insert d.key

  -- 5. Orphaned theorems: theorems whose transitive cone references dead or excluded runtime declarations
  let mut orphanedTheorems : Array (DeclInfo × Array String) := #[]
  for td in thmDecls do
    if !td.inScope then continue
    let cone := thmReachMap.getD td.key {}
    let mut deadSubjects : Array String := #[]
    for k in cone.toArray do
      if deadRuntimeKeys.contains k then
        if let some dd := declMap.get? k then
          if !deadSubjects.contains dd.name then
            deadSubjects := deadSubjects.push dd.name
    if !deadSubjects.isEmpty then
      let sortedSubj := Toolchain.sortByteOrder deadSubjects
      orphanedTheorems := orphanedTheorems.push (td, sortedSubj)

  return {
    runtimeReachable := rtReach
    proofSeededReachable := proofReach
    unreachableDecls
    proofAnchoredDecls
    orphanedTheorems
    excludedDecls
  }

private def declInfoToJson (d : DeclInfo) (extra : List (String × Lean.Json) := []) : Lean.Json :=
  Lean.Json.mkObj ([
    ("name", .str d.name),
    ("fullName", .str d.fullName),
    ("module", .str d.module),
    ("package", .str d.package),
    ("kind", .str d.kind),
    ("role", .str d.role),
    ("file", .str d.file),
    ("relFile", .str d.relFile),
    ("origin", .str d.origin),
    ("line", .num d.line),
    ("col", .num d.col),
    ("startLine", .num d.startLine),
    ("endLine", .num d.endLine),
    ("lineCount", .num d.lineCount)
  ] ++ extra)

private def sumUniqueSpanLines (items : Array DeclInfo) : Nat := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut total : Nat := 0
  for d in items do
    let spanId := s!"{d.relFile}:{d.startLine}:{d.endLine}"
    if !seen.contains spanId then
      seen := seen.insert spanId
      total := total + d.lineCount
  return total

/-- Run cross-module reachability & dead-code analysis for `projectDir`, returning structured JSON
    plus human-readable `Diag` warnings suitable for `lakeport check`. -/
def analyzeReachability (projectDir : System.FilePath) (opts : ReachabilityOptions := {}) :
    IO (Except String (Lean.Json × Array Diag)) := do
  if !Project.allBuildTargets.contains opts.target then
    return .error s!"invalid target '{opts.target}' (expected web|android|ios|macos|linux|windows)"
  let absRoot ← Project.resolvePath projectDir
  let app ← match ← Project.loadPackage absRoot with
    | .ok p => pure p
    | .error e => return .error e.toString
  let pkgs := Project.allPackages app
  let mods ← match ← Project.discoverModules app opts.target with
    | .ok ms => pure ms
    | .error e => return .error e.toString

  let dotDir := app.root / ".lakeport"
  let genDir := dotDir / (if opts.target == "web" then "gen" else s!"gen-{opts.target}")
  let oleanDir := dotDir / "build" / opts.target / "olean"

  -- Auto-compile if `ensureCompiled` is requested OR if non-SDK `.ilean` files are missing
  let mut needsCompile := opts.ensureCompiled
  if !needsCompile then
    for m in mods do
      let pkgOpt := pkgs.find? (fun p => p.root.toString == m.pkgRoot.toString)
      let isSdk := pkgOpt.map (·.isSdk) |>.getD false
      if !isSdk then
        let ip := oleanDir / (m.rel ++ ".ilean")
        if !(← ip.pathExists) then
          needsCompile := true
  if needsCompile then
    match ← Build.checkProject absRoot opts.target true true with
    | .ok _ => pure ()
    | .error (.buildFailed diags phase) =>
      let errs := diags.filter (·.severity == "error")
      let firstMsg := errs[0]?.map Diag.format |>.getD phase
      return .error s!"cannot compute reachability until project typechecks ({phase}: {firstMsg})"
    | .error e =>
      return .error e.toString

  -- Load non-SDK modules + synthetic `LakeportAppRoot` if present
  let mut modDataArr : Array ModuleGraphData := #[]
  let rootIlean := oleanDir / (Build.rootModuleName ++ ".ilean")
  if ← rootIlean.pathExists then
    let rootMod : Module := {
      name := Build.rootModuleName
      pkgName := app.name
      pkgRoot := app.root
      pkgSrcDir := app.srcDir
      kind := "root"
      source := dotDir / "LakeportAppRoot.lean"
      baseSource := dotDir / "LakeportAppRoot.lean"
    }
    if let some rmd ← loadModuleIlean absRoot genDir rootIlean rootMod false true then
      modDataArr := modDataArr.push rmd

  let mut missingIleanMods : Array String := #[]
  for m in mods do
    let pkgOpt := pkgs.find? (fun p => p.root.toString == m.pkgRoot.toString)
    let isSdk := pkgOpt.map (·.isSdk) |>.getD false
    if isSdk then continue
    let inScope :=
      if opts.includeDeps then true
      else isSubpathOrEq app.root m.pkgRoot
    let ip := oleanDir / (m.rel ++ ".ilean")
    match ← loadModuleIlean absRoot genDir ip m false inScope with
    | some md => modDataArr := modDataArr.push md
    | none => if inScope then missingIleanMods := missingIleanMods.push m.name

  -- Build module import map and compute runtime module closure from `LakeportAppRoot` / `entry`
  let mut importMap : Std.HashMap String (Array String) := {}
  for md in modDataArr do
    importMap := importMap.insert md.mod.name md.directImports

  let startMod :=
    if importMap.contains Build.rootModuleName then some Build.rootModuleName
    else app.lakeport.entry

  let mut runtimeModSet : Std.HashSet String := {}
  if let some sm := startMod then
    let mut mq : Array String := #[sm]
    let mut mcur : Nat := 0
    while mcur < mq.size do
      let cur := mq[mcur]!
      mcur := mcur + 1
      if !runtimeModSet.contains cur then
        runtimeModSet := runtimeModSet.insert cur
        for imp in importMap.getD cur #[] do
          if !runtimeModSet.contains imp && importMap.contains imp then
            mq := mq.push imp

  -- Classify proof/spec modules (`*Laws`, `*Spec`, or non-runtime modules containing `theorem` / `: Prop`)
  let mut proofSpecModSet : Std.HashSet String := {}
  for md in modDataArr do
    if md.mod.name == Build.rootModuleName then continue
    let outsideRt := !runtimeModSet.contains md.mod.name
    let hasProofOrSpec := md.decls.any fun d => d.role == "theorem" || d.role == "spec"
    if outsideRt && (isProofModuleName md.mod.name || hasProofOrSpec) then
      proofSpecModSet := proofSpecModSet.insert md.mod.name

  --Compute proof-imported module closure so modules neither in runtime nor imported by proofs are flagged
  let mut proofImportedMods : Std.HashSet String := {}
  let mut pq : Array String := proofSpecModSet.toArray
  let mut pcur : Nat := 0
  while pcur < pq.size do
    let cur := pq[pcur]!
    pcur := pcur + 1
    if !proofImportedMods.contains cur then
      proofImportedMods := proofImportedMods.insert cur
      for imp in importMap.getD cur #[] do
        if !proofImportedMods.contains imp && importMap.contains imp then
          pq := pq.push imp

  -- Finalize `allDecls` (promoting helper defs inside dedicated `proofSpecModSet` modules to `role := "spec"`)
  let mut allDecls : Array DeclInfo := #[]
  let mut declMap : Std.HashMap String DeclInfo := {}
  for md in modDataArr do
    let isPsMod := proofSpecModSet.contains md.mod.name
    for d0 in md.decls do
      let d :=
        if isPsMod && d0.role == "runtime" then { d0 with role := "spec" }
        else d0
      allDecls := allDecls.push d
      declMap := declMap.insert d.key d

  -- Resolve constant reference edges across all non-SDK declarations
  let mut outEdges : Std.HashMap String (Array String) := {}
  let mut topAttrRefs : Std.HashMap String (Array String) := {}
  for md in modDataArr do
    for (tMod, tName, callerOpt) in md.rawRefs do
      let some targetKey := resolveDeclKey? declMap tMod tName | continue
      match callerOpt with
      | some callerSym =>
        if let some callerKey := resolveDeclKey? declMap md.mod.name callerSym then
          if callerKey != targetKey then
            let prev := outEdges.getD callerKey #[]
            if !prev.contains targetKey then
              outEdges := outEdges.insert callerKey (prev.push targetKey)
      | none =>
        let prev := topAttrRefs.getD md.mod.name #[]
        if !prev.contains targetKey then
          topAttrRefs := topAttrRefs.insert md.mod.name (prev.push targetKey)

  -- Sort `allDecls` deterministically by `(relFile, startLine, col, name)`
  let sortedDecls := allDecls.qsort fun a b =>
    if a.relFile != b.relFile then Toolchain.byteLt a.relFile b.relFile
    else if a.startLine != b.startLine then a.startLine < b.startLine
    else if a.col != b.col then a.col < b.col
    else Toolchain.byteLt a.name b.name

  -- Unreachable non-proof modules
  let mut unreachableModsJson : Array Lean.Json := #[]
  let mut diagList : Array Diag := #[]
  for md in modDataArr do
    if !md.inScope || md.mod.name == Build.rootModuleName then continue
    let mName := md.mod.name
    let inRt := runtimeModSet.contains mName && !opts.excludeModules.contains mName
    let isPs := proofSpecModSet.contains mName
    if !inRt && !isPs && !opts.excludeModules.contains mName then
      let onlyProofs := proofImportedMods.contains mName
      let relF := relToRoot absRoot md.mod.source
      unreachableModsJson := unreachableModsJson.push <| Lean.Json.mkObj [
        ("module", .str mName),
        ("package", .str md.mod.pkgName),
        ("file", .str md.mod.source.toString),
        ("relFile", .str relF),
        ("importedOnlyByProofs", .bool onlyProofs),
        ("declarationCount", .num md.decls.size)
      ]
      let msg :=
        if onlyProofs then
          s!"module '{mName}' is unreachable from app runtime (imported only by proof/spec modules)"
        else
          s!"module '{mName}' is unreachable from app runtime and all proof modules"
      diagList := diagList.push {
        file := relF, line := 1, col := 1,
        message := msg, code := "unused-module", severity := "warning"
      }

  -- Run baseline pass + optional exclusion ("what-if") pass
  let hasExclusions := !opts.excludeModules.isEmpty || !opts.excludeSymbols.isEmpty
  let baselinePass := runGraphPass sortedDecls declMap outEdges topAttrRefs runtimeModSet app.lakeport.entry #[] #[]
  let activePass :=
    if hasExclusions then
      runGraphPass sortedDecls declMap outEdges topAttrRefs runtimeModSet app.lakeport.entry opts.excludeModules opts.excludeSymbols
    else
      baselinePass

  -- Emit warnings for `activePass` unreachable & proof-anchored declarations
  for d in activePass.unreachableDecls do
    diagList := diagList.push {
      file := d.relFile
      line := d.line
      col := d.col
      message := s!"unused {d.kind} `{d.name}` is unreachable from both app runtime and proofs (lines {d.startLine}-{d.endLine}, {d.lineCount} line(s))"
      code := "unused-decl"
      severity := "warning"
    }

  for (d, anchors) in activePass.proofAnchoredDecls do
    let anchorNames := anchors.map (·.name)
    let preview := ", ".intercalate (anchorNames.extract 0 (Nat.min 3 anchorNames.size)).toList
    let more := if anchorNames.size > 3 then s!" (+{anchorNames.size - 3} more)" else ""
    diagList := diagList.push {
      file := d.relFile
      line := d.line
      col := d.col
      message := s!"runtime-unreachable {d.kind} `{d.name}` (lines {d.startLine}-{d.endLine}) is referenced only by proof theorem(s): {preview}{more}"
      code := "proof-anchored-decl"
      severity := "warning"
    }

  for (td, subjs) in activePass.orphanedTheorems do
    let preview := ", ".intercalate (subjs.extract 0 (Nat.min 3 subjs.size)).toList
    let more := if subjs.size > 3 then s!" (+{subjs.size - 3} more)" else ""
    diagList := diagList.push {
      file := td.relFile
      line := td.line
      col := td.col
      message := s!"orphaned {td.kind} `{td.name}` (lines {td.startLine}-{td.endLine}, {td.lineCount} line(s)) depends on runtime-unreachable symbol(s): {preview}{more}"
      code := "orphaned-theorem"
      severity := "warning"
    }

  let inScopeUserDecls := sortedDecls.filter fun d => d.inScope && d.role != "root"
  let inScopeRtDecls := inScopeUserDecls.filter (·.role == "runtime")
  let inScopeThmDecls := inScopeUserDecls.filter (·.role == "theorem")
  let liveRtCount := (inScopeRtDecls.filter fun d => activePass.runtimeReachable.contains d.key).size

  let unreachableLines := sumUniqueSpanLines activePass.unreachableDecls
  let proofAnchoredOnlyDecls := activePass.proofAnchoredDecls.map (·.1)
  let proofAnchoredLines := sumUniqueSpanLines proofAnchoredOnlyDecls
  let orphanedThmOnlyDecls := activePass.orphanedTheorems.map (·.1)
  let orphanedThmLines := sumUniqueSpanLines orphanedThmOnlyDecls
  let excludedLines := sumUniqueSpanLines activePass.excludedDecls
  let totalRemovableLines :=
    sumUniqueSpanLines (activePass.excludedDecls ++ activePass.unreachableDecls ++ proofAnchoredOnlyDecls ++ orphanedThmOnlyDecls)

  let unreachableJson := activePass.unreachableDecls.map (declInfoToJson ·)
  let proofAnchoredJson := activePass.proofAnchoredDecls.map fun (d, anchors) =>
    declInfoToJson d [
      ("anchoringTheoremCount", .num anchors.size),
      ("anchoringTheorems", .arr (anchors.map fun t => Lean.Json.mkObj [
        ("name", .str t.name),
        ("module", .str t.module),
        ("relFile", .str t.relFile),
        ("startLine", .num t.startLine),
        ("endLine", .num t.endLine),
        ("lineCount", .num t.lineCount)
      ]))
    ]
  let orphanedThmsJson := activePass.orphanedTheorems.map fun (t, subjs) =>
    declInfoToJson t [
      ("unreachableRuntimeSubjects", .arr (subjs.map .str))
    ]

  -- Compute `whatIfImpact` delta when `excludeSymbols` or `excludeModules` was supplied
  let whatIfJson : Lean.Json :=
    if !hasExclusions then .null
    else
      let baseUnreachKeys : Std.HashSet String :=
        baselinePass.unreachableDecls.foldl (init := {}) fun s d => s.insert d.key
      let baseAnchoredKeys : Std.HashSet String :=
        baselinePass.proofAnchoredDecls.foldl (init := {}) fun s (d, _) => s.insert d.key
      let baseOrphanKeys : Std.HashSet String :=
        baselinePass.orphanedTheorems.foldl (init := {}) fun s (d, _) => s.insert d.key
      let newlyUnreach := activePass.unreachableDecls.filter fun d =>
        !baseUnreachKeys.contains d.key && !baseAnchoredKeys.contains d.key
      let newlyAnchored := activePass.proofAnchoredDecls.filter fun (d, _) =>
        !baseAnchoredKeys.contains d.key && !baseUnreachKeys.contains d.key
      let newlyOrphaned := activePass.orphanedTheorems.filter fun (d, _) =>
        !baseOrphanKeys.contains d.key
      let cascadeDecls := activePass.excludedDecls ++ newlyUnreach ++ (newlyAnchored.map (·.1)) ++ (newlyOrphaned.map (·.1))
      Lean.Json.mkObj [
        ("excludeSymbols", .arr (opts.excludeSymbols.map .str)),
        ("excludeModules", .arr (opts.excludeModules.map .str)),
        ("excludedDeclarationCount", .num activePass.excludedDecls.size),
        ("excludedLines", .num excludedLines),
        ("newlyUnreachableDeclarationCount", .num newlyUnreach.size),
        ("newlyProofAnchoredDeclarationCount", .num newlyAnchored.size),
        ("newlyOrphanedTheoremCount", .num newlyOrphaned.size),
        ("totalCascadeRemovableLines", .num (sumUniqueSpanLines cascadeDecls)),
        ("excludedDeclarations", .arr (activePass.excludedDecls.map (declInfoToJson ·))),
        ("newlyUnreachableDeclarations", .arr (newlyUnreach.map (declInfoToJson ·))),
        ("newlyProofAnchoredDeclarations", .arr (newlyAnchored.map fun (d, anchors) =>
          declInfoToJson d [("anchoringTheorems", .arr (anchors.map fun t => .str t.name))])),
        ("newlyOrphanedTheorems", .arr (newlyOrphaned.map fun (t, subjs) =>
          declInfoToJson t [("unreachableRuntimeSubjects", .arr (subjs.map .str))]))
      ]

  let clean :=
    activePass.unreachableDecls.isEmpty &&
    activePass.proofAnchoredDecls.isEmpty &&
    unreachableModsJson.isEmpty

  let payload := Lean.Json.mkObj ([
    ("projectRoot", .str absRoot.toString),
    ("projectName", .str app.name),
    ("target", .str opts.target),
    ("entryRoot", match startMod with | some s => .str s | none => .null),
    ("clean", .bool clean),
    ("summary", Lean.Json.mkObj [
      ("totalProjectDeclarations", .num inScopeUserDecls.size),
      ("runtimeDeclarationsTotal", .num inScopeRtDecls.size),
      ("runtimeDeclarationsReachable", .num liveRtCount),
      ("theoremDeclarationsTotal", .num inScopeThmDecls.size),
      ("unreachableDeclarationCount", .num activePass.unreachableDecls.size),
      ("unreachableLines", .num unreachableLines),
      ("proofAnchoredRuntimeDeclarationCount", .num activePass.proofAnchoredDecls.size),
      ("proofAnchoredRuntimeLines", .num proofAnchoredLines),
      ("orphanedTheoremCount", .num activePass.orphanedTheorems.size),
      ("orphanedTheoremLines", .num orphanedThmLines),
      ("unreachableModuleCount", .num unreachableModsJson.size),
      ("totalRemovableLines", .num totalRemovableLines)
    ]),
    ("runtimeModules", .arr ((Toolchain.sortByteOrder (runtimeModSet.toArray.filter (· != Build.rootModuleName))).map .str)),
    ("proofAndSpecModules", .arr ((Toolchain.sortByteOrder proofSpecModSet.toArray).map .str)),
    ("unreachableModules", .arr unreachableModsJson),
    ("unreachableDeclarations", .arr unreachableJson),
    ("proofAnchoredDeclarations", .arr proofAnchoredJson),
    ("orphanedTheorems", .arr orphanedThmsJson)
  ] ++
  (if hasExclusions then [("whatIfImpact", whatIfJson)] else []) ++
  (if !missingIleanMods.isEmpty then [("missingIleanModules", .arr (missingIleanMods.map .str))] else []))

  return .ok (payload, diagList)

end LakeportCli.Reachability
