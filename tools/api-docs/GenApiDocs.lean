import Lean

open Lean
open Lean.Meta

namespace GenApiDocs

structure DeclEntry where
  pkg : String
  modName : String
  ns : String
  name : String
  shortName : String
  kind : String -- "structure" | "class" | "inductive" | "def" | "abbrev" | "opaque" | "theorem" | "field" | "constructor"
  isProof : Bool
  parent : Option String := none
  signature : String
  docstring : String
  sourceFile : String
  sourceLine : Nat
  deriving Inhabited

structure PackageSpec where
  pkgName : String
  modules : Array Name
  deriving Inhabited

private def hasSubstr (s sub : String) : Bool :=
  !sub.isEmpty && (s.splitOn sub).length > 1

private def getLastComponent : Name → String
  | .str _ s => s
  | .num _ n => toString n
  | .anonymous => ""

private def getNamespaceStr : Name → String
  | .str .anonymous _ => "(root)"
  | .str parent _ => parent.toString
  | .num parent _ => parent.toString
  | .anonymous => "(root)"

private def hasCompilerInstSegment : Name → Bool
  | .anonymous => false
  | .str parent seg =>
    (seg.startsWith "inst" && (seg.toList.drop 4 |>.head?.map Char.isUpper |>.getD false)) ||
    seg.startsWith "brecOn" ||
    seg.startsWith "binductionOn" ||
    seg.startsWith "below" ||
    seg.startsWith "ibelow" ||
    seg.startsWith "ctorElim" ||
    seg.startsWith "noConfusion" ||
    seg.startsWith "match_" ||
    hasCompilerInstSegment parent
  | .num parent _ => hasCompilerInstSegment parent

private def isEnumAutoOfNat (env : Environment) (n : Name) : Bool :=
  match n with
  | .str parent "ofNat" =>
    match env.find? parent with
    | some (.inductInfo _) => true
    | _ => false
  | _ => false

private def isAuxOrCompilerName (env : Environment) (n : Name) : Bool :=
  if isPrivateName n || n.isInternal || n.isInternalDetail then
    true
  else if isAuxRecursor env n || isNoConfusion env n || isMatcherCore env n then
    true
  else if hasCompilerInstSegment n || isEnumAutoOfNat env n then
    true
  else
    let s := n.toString
    let last := getLastComponent n
    last.startsWith "_" ||
    hasSubstr s "._proof_" ||
    hasSubstr s ".match_" ||
    hasSubstr s ".eq_" ||
    hasSubstr s "._sunfold" ||
    hasSubstr s "._unary" ||
    hasSubstr s "._default" ||
    hasSubstr s "._cstage" ||
    hasSubstr s "._closed_" ||
    hasSubstr s "._lam_" ||
    hasSubstr s "._rarg" ||
    hasSubstr s "._boxed" ||
    hasSubstr s "._impl" ||
    hasSubstr s ".mk.inj" ||
    s.endsWith ".rec" ||
    s.endsWith ".recOn" ||
    s.endsWith ".casesOn" ||
    s.endsWith ".brecOn" ||
    s.endsWith ".binductionOn" ||
    s.endsWith ".below" ||
    s.endsWith ".ibelow" ||
    s.endsWith ".noConfusion" ||
    s.endsWith ".noConfusionType" ||
    s.endsWith ".ctorIdx" ||
    s.endsWith ".toCtorIdx" ||
    s.endsWith ".ctorElim" ||
    s.endsWith ".ctorElimType" ||
    s.endsWith ".elim" ||
    s.endsWith ".inj" ||
    s.endsWith ".injEq" ||
    s.endsWith ".sizeOf_spec" ||
    s.endsWith ".induct" ||
    s.endsWith ".induct_unfolding" ||
    s.endsWith ".fun_cases" ||
    s.endsWith ".fun_cases_unfolding" ||
    s.endsWith ".eq_def" ||
    s.endsWith ".eq_unfold" ||
    s.endsWith ".default" && hasSubstr s ".inst" ||
    (last.startsWith "beq" && last.endsWith "_") ||
    (last.startsWith "decEq" && last.endsWith "_") ||
    (last.startsWith "repr" && last.endsWith "_")

private def isStructPropProj (env : Environment) (cName : Name) (val : Expr) : Bool :=
  match cName with
  | .str parent _ =>
    match env.find? parent with
    | some (.inductInfo ind) =>
      if ind.ctors.length != 1 then false
      else
        let rec stripLams : Expr → Expr
          | .lam _ _ b _ => stripLams b
          | e => e
        match stripLams val with
        | .proj sName _ _ => sName == ind.name
        | e =>
          match e.getAppFn with
          | .const fn _ => fn == ind.name ++ `casesOn || fn == ind.name ++ `rec
          | _ => false
    | _ => false
  | _ => false

private def collapseWhitespace (s : String) : String :=
  let lines := (s.splitOn "\n").map (fun l => l.trimAscii.toString)
  let nonEmpty := lines.filter (!·.isEmpty)
  " ".intercalate nonEmpty

private def ppTypeStr (env : Environment) (e : Expr) : IO String := do
  let opts := Options.empty
    |>.setBool `pp.universes false
    |>.setBool `pp.explicit false
    |>.setBool `pp.all false
    |>.setBool `pp.unicode.fun true
  let coreCtx : Core.Context := {
    fileName := "<api-doc>"
    fileMap := FileMap.ofString ""
    options := opts
  }
  let coreState : Core.State := { env := env }
  let act : MetaM String := do
    let fmt ← PrettyPrinter.ppExpr e
    pure (fmt.pretty 100)
  try
    let ((res, _), _) ← (act.run {} {}).toIO coreCtx coreState
    pure res
  catch _ =>
    pure (toString e)

private def isTypeclassInstance (env : Environment) (n : Name) : IO Bool := do
  let coreCtx : Core.Context := {
    fileName := "<api-doc>"
    fileMap := FileMap.ofString ""
  }
  let coreState : Core.State := { env := env }
  try
    let (b, _) ← (Meta.isInstance n).toIO coreCtx coreState
    pure b
  catch _ =>
    pure false

private def getDeclLine (env : Environment) (n : Name) : IO Nat := do
  let coreCtx : Core.Context := {
    fileName := "<api-doc>"
    fileMap := FileMap.ofString ""
  }
  let coreState : Core.State := { env := env }
  try
    let act : CoreM (Option DeclarationRanges) := Lean.findDeclarationRanges? n
    let (rangesOpt, _) ← act.toIO coreCtx coreState
    match rangesOpt with
    | some ranges => pure ranges.range.pos.line
    | none => pure 1
  catch _ =>
    pure 1

private def getDocStringClean (env : Environment) (n : Name) : IO String := do
  match ← Lean.findDocString? env n with
  | some s => pure s.trimAscii.toString
  | none => pure ""

private def formatSource (file : String) (line : Nat) : String :=
  if file.isEmpty then s!":{line}" else s!"{file}:{line}"

private def declToJson (d : DeclEntry) : Lean.Json :=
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
    ("source", .str (formatSource d.sourceFile d.sourceLine))
  ]
  let fields := match d.parent with
    | some p => base ++ [("parent", .str p)]
    | none => base
  Lean.Json.mkObj fields

private def byteLt (a b : String) : Bool :=
  let ba := a.toUTF8
  let bb := b.toUTF8
  let n := min ba.size bb.size
  let rec go (i : Nat) : Bool :=
    if i >= n then ba.size < bb.size
    else
      let x := ba.get! i
      let y := bb.get! i
      if x == y then go (i + 1) else x < y
  go 0

private def extractModuleDecls (env : Environment) (pkgName : String) (modName : Name)
    (sourceFile : String) : IO (Array DeclEntry) := do
  let some modIdx := env.getModuleIdx? modName
    | throw <| IO.userError s!"module not found in environment: {modName}"
  let modData := env.header.moduleData[modIdx.toNat]!
  let modStr := modName.toString
  let mut entries : Array DeclEntry := #[]

  -- First, collect structure constructors and structure projections so we attach them to structures
  -- instead of duplicating them as standalone defs.
  let mut structCtors : NameSet := {}
  let mut structProjNames : NameSet := {}
  let mut inductCtorNames : NameSet := {}
  for cName in modData.constNames do
    if isAuxOrCompilerName env cName then continue
    match env.find? cName with
    | some (.inductInfo ind) =>
      if isStructure env cName then
        for ctor in ind.ctors do
          structCtors := structCtors.insert ctor
        if let some sInfo := getStructureInfo? env cName then
          for fi in sInfo.fieldInfo do
            structProjNames := structProjNames.insert fi.projFn
      else
        for ctor in ind.ctors do
          inductCtorNames := inductCtorNames.insert ctor
    | _ => pure ()

  for cName in modData.constNames do
    if isAuxOrCompilerName env cName then continue
    if structCtors.contains cName || structProjNames.contains cName || inductCtorNames.contains cName then
      continue
    if env.isProjectionFn cName then continue
    let isInst ← isTypeclassInstance env cName
    if isInst then continue
    -- Skip auto-generated deriving helpers (`BEq`, `DecidableEq`, `Repr`, `Ord`) that are not registered as instances
    let last := getLastComponent cName
    if last.startsWith "inst" then continue

    match env.find? cName with
    | some (.inductInfo ind) =>
      let isClassDecl := isClass env cName
      let isStructDecl := isStructure env cName
      let kind := if isClassDecl then "class" else if isStructDecl then "structure" else "inductive"
      let sig ← ppTypeStr env ind.type
      let doc ← getDocStringClean env cName
      let line ← getDeclLine env cName
      entries := entries.push {
        pkg := pkgName
        modName := modStr
        ns := getNamespaceStr cName
        name := cName.toString
        shortName := last
        kind := kind
        isProof := false
        signature := sig
        docstring := doc
        sourceFile := sourceFile
        sourceLine := line
      }
      if isStructDecl then
        if let some sInfo := getStructureInfo? env cName then
          let mut fieldEntries : Array DeclEntry := #[]
          for fi in sInfo.fieldInfo do
            if isAuxOrCompilerName env fi.projFn then continue
            if fi.subobject?.isSome then continue
            match env.find? fi.projFn with
            | some fInfo =>
              let fSig ← ppTypeStr env fInfo.type
              let fDoc ← getDocStringClean env fi.projFn
              let fLine ← getDeclLine env fi.projFn
              let fLineResolved := if fLine <= 1 then line else fLine
              fieldEntries := fieldEntries.push {
                pkg := pkgName
                modName := modStr
                ns := getNamespaceStr cName
                name := fi.projFn.toString
                shortName := fi.fieldName.toString
                kind := "field"
                isProof := false
                parent := some cName.toString
                signature := fSig
                docstring := fDoc
                sourceFile := sourceFile
                sourceLine := fLineResolved
              }
            | none => pure ()
          fieldEntries := fieldEntries.qsort fun a b =>
            if a.sourceLine != b.sourceLine then a.sourceLine < b.sourceLine
            else byteLt a.shortName b.shortName
          entries := entries ++ fieldEntries
      else
        for ctor in ind.ctors do
          match env.find? ctor with
          | some (.ctorInfo ci) =>
            let cSig ← ppTypeStr env ci.type
            let cDoc ← getDocStringClean env ctor
            let cLine ← getDeclLine env ctor
            let cLineResolved := if cLine <= 1 then line else cLine
            entries := entries.push {
              pkg := pkgName
              modName := modStr
              ns := getNamespaceStr cName
              name := ctor.toString
              shortName := getLastComponent ctor
              kind := "constructor"
              isProof := false
              parent := some cName.toString
              signature := cSig
              docstring := cDoc
              sourceFile := sourceFile
              sourceLine := cLineResolved
            }
          | _ => pure ()
    | some (.defnInfo d) =>
      -- Skip structure parent coercion defs (`toParent`) or internal matchers
      let kind := match d.hints with
        | .abbrev => "abbrev"
        | _ => "def"
      let sig ← ppTypeStr env d.type
      let doc ← getDocStringClean env cName
      let line ← getDeclLine env cName
      entries := entries.push {
        pkg := pkgName
        modName := modStr
        ns := getNamespaceStr cName
        name := cName.toString
        shortName := last
        kind := kind
        isProof := false
        signature := sig
        docstring := doc
        sourceFile := sourceFile
        sourceLine := line
      }
    | some (.opaqueInfo o) =>
      let sig ← ppTypeStr env o.type
      let doc ← getDocStringClean env cName
      let line ← getDeclLine env cName
      entries := entries.push {
        pkg := pkgName
        modName := modStr
        ns := getNamespaceStr cName
        name := cName.toString
        shortName := last
        kind := "opaque"
        isProof := false
        signature := sig
        docstring := doc
        sourceFile := sourceFile
        sourceLine := line
      }
    | some (.thmInfo t) =>
      if isStructPropProj env cName t.value then continue
      let sig ← ppTypeStr env t.type
      let doc ← getDocStringClean env cName
      let line ← getDeclLine env cName
      entries := entries.push {
        pkg := pkgName
        modName := modStr
        ns := getNamespaceStr cName
        name := cName.toString
        shortName := last
        kind := "theorem"
        isProof := true
        signature := sig
        docstring := doc
        sourceFile := sourceFile
        sourceLine := line
      }
    | _ => pure ()

  return entries

private def kindRank : String → Nat
  | "structure" => 0
  | "class" => 1
  | "inductive" => 2
  | "abbrev" => 3
  | "def" => 4
  | "opaque" => 5
  | "theorem" => 6
  | _ => 7

private def renderPackageMarkdown (pkgName : String) (modules : Array Name)
    (entries : Array DeclEntry) : String := Id.run do
  let mut out : Array String := #[]
  out := out.push s!"# {pkgName} API Reference"
  out := out.push ""
  out := out.push "> Generated directly from Lean 4.35 `Lean.Environment` declarations by `tools/api-docs/generate.sh`."
  out := out.push "> Do not edit by hand; update docstrings in the Lean sources and run `bash tools/api-docs/generate.sh`."
  out := out.push ""

  let modList := ", ".intercalate (modules.toList.map (fun m => s!"`{m}`"))
  let topApi := entries.filter (fun e => !e.isProof && e.parent.isNone)
  let thms := entries.filter (fun e => e.isProof)
  out := out.push s!"**Modules:** {modList}"
  out := out.push s!"**Public declarations:** {topApi.size} API declarations, {thms.size} theorems/proofs"
  out := out.push ""

  -- Build child map (parent name -> fields/constructors)
  let mut childrenByParent : Std.HashMap String (Array DeclEntry) := {}
  for e in entries do
    if let some p := e.parent then
      let cur := childrenByParent.getD p #[]
      childrenByParent := childrenByParent.insert p (cur.push e)

  -- Collect distinct namespaces in stable sorted order
  let mut nsSet : Array String := #[]
  for e in entries do
    if e.parent.isNone && !nsSet.contains e.ns then
      nsSet := nsSet.push e.ns
  nsSet := nsSet.qsort byteLt

  -- Table of contents
  out := out.push "## Namespaces"
  out := out.push ""
  for ns in nsSet do
    let nsApi := entries.filter (fun e => e.ns == ns && !e.isProof && e.parent.isNone)
    let nsThm := entries.filter (fun e => e.ns == ns && e.isProof)
    out := out.push s!"- `{ns}` ({nsApi.size} API, {nsThm.size} proofs)"
  out := out.push ""

  for ns in nsSet do
    out := out.push s!"## Namespace `{ns}`"
    out := out.push ""

    let nsApi := (entries.filter (fun e => e.ns == ns && !e.isProof && e.parent.isNone)).qsort fun a b =>
      let ra := kindRank a.kind
      let rb := kindRank b.kind
      if ra != rb then ra < rb
      else if a.sourceFile != b.sourceFile then byteLt a.sourceFile b.sourceFile
      else if a.sourceLine != b.sourceLine then a.sourceLine < b.sourceLine
      else byteLt a.name b.name

    for d in nsApi do
      out := out.push s!"### `{d.name}` ({d.kind})"
      out := out.push ""
      out := out.push s!"- **Module:** `{d.modName}`"
      out := out.push s!"- **Source:** `{formatSource d.sourceFile d.sourceLine}`"
      out := out.push ""
      out := out.push "```lean"
      out := out.push s!"{d.kind} {d.name} : {d.signature}"
      out := out.push "```"
      if !d.docstring.isEmpty then
        out := out.push ""
        out := out.push d.docstring

      let children := childrenByParent.getD d.name #[]
      if !children.isEmpty then
        let secTitle := if d.kind == "inductive" then "Constructors" else "Fields"
        out := out.push ""
        out := out.push s!"**{secTitle}:**"
        out := out.push ""
        for ch in children do
          let oneLineSig := collapseWhitespace ch.signature
          if ch.docstring.isEmpty then
            out := out.push s!"- `{ch.shortName}` : `{oneLineSig}` (`{formatSource ch.sourceFile ch.sourceLine}`)"
          else
            let oneLineDoc := collapseWhitespace ch.docstring
            out := out.push s!"- `{ch.shortName}` : `{oneLineSig}` — {oneLineDoc} (`{formatSource ch.sourceFile ch.sourceLine}`)"
      out := out.push ""

    let nsThms := (entries.filter (fun e => e.ns == ns && e.isProof)).qsort fun a b =>
      if a.sourceFile != b.sourceFile then byteLt a.sourceFile b.sourceFile
      else if a.sourceLine != b.sourceLine then a.sourceLine < b.sourceLine
      else byteLt a.name b.name

    if !nsThms.isEmpty then
      out := out.push "<details>"
      out := out.push s!"<summary>Proofs / Theorems in `{ns}` ({nsThms.size})</summary>"
      out := out.push ""
      for t in nsThms do
        out := out.push s!"- **`{t.name}`** (proof, `{formatSource t.sourceFile t.sourceLine}`)"
        out := out.push "  ```lean"
        out := out.push s!"  theorem {t.name} : {collapseWhitespace t.signature}"
        out := out.push "  ```"
        if !t.docstring.isEmpty then
          out := out.push s!"  {collapseWhitespace t.docstring}"
      out := out.push ""
      out := out.push "</details>"
      out := out.push ""

  return "\n".intercalate out.toList ++ "\n"

private def loadAllowlist (path : System.FilePath) : IO (Array String) := do
  if !(← path.pathExists) then
    return #[]
  let raw ← IO.FS.readFile path
  let lines := (raw.splitOn "\n").map (fun l => l.trimAscii.toString)
  let filtered := lines.filter fun l => !l.isEmpty && !l.startsWith "#"
  return filtered.toArray

private def parseModuleName (s : String) : Name :=
  (s.splitOn ".").foldl Name.str .anonymous

structure CliOpts where
  outDir : String := "docs/api"
  lintMode : Bool := false
  allowlistPath : String := "tools/api-docs/docstring-allowlist.txt"
  writeAllowlistPath : Option String := none
  sourceMap : Std.HashMap String String := {}
  packages : Array PackageSpec := #[]
  deriving Inhabited

private def parseCliArgs (args : List String) : Except String CliOpts := Id.run do
  let mut opts : CliOpts := {}
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--out-dir" :: v :: tl =>
      opts := { opts with outDir := v }
      rest := tl
    | "--lint" :: tl =>
      opts := { opts with lintMode := true }
      rest := tl
    | "--allowlist" :: v :: tl =>
      opts := { opts with allowlistPath := v }
      rest := tl
    | "--write-allowlist" :: v :: tl =>
      opts := { opts with writeAllowlistPath := some v }
      rest := tl
    | "--source-map" :: v :: tl =>
      match v.splitOn "=" with
      | [m, p] =>
        opts := { opts with sourceMap := opts.sourceMap.insert m p }
        rest := tl
      | _ => return .error s!"invalid --source-map '{v}', expected Module=path"
    | "--package" :: v :: tl =>
      match v.splitOn ":" with
      | [pkg, modsRaw] =>
        let mods := ((modsRaw.splitOn ",").filter (!·.isEmpty)).toArray.map parseModuleName
        opts := { opts with packages := opts.packages.push { pkgName := pkg, modules := mods } }
        rest := tl
      | _ => return .error s!"invalid --package '{v}', expected PkgName:Mod1,Mod2"
    | other :: _ =>
      return .error s!"unknown argument '{other}'"
    | [] => break
  if opts.packages.isEmpty then
    return .error "at least one --package PkgName:Mod1,Mod2 is required"
  return .ok opts

unsafe def runMain (args : List String) : IO UInt32 := do
  let opts ← match parseCliArgs args with
    | .ok o => pure o
    | .error e =>
      IO.eprintln s!"GenApiDocs: {e}"
      return 2

  Lean.initSearchPath (← Lean.findSysroot)
  Lean.enableInitializersExecution
  let mut allImports : Array Import := #[]
  let mut seenMods : NameSet := {}
  for p in opts.packages do
    for m in p.modules do
      if !seenMods.contains m then
        seenMods := seenMods.insert m
        allImports := allImports.push { module := m : Import }

  let env ← Lean.importModules allImports {} (trustLevel := 0) (loadExts := true)

  let mut allEntries : Array DeclEntry := #[]
  let mut pkgEntries : Array (PackageSpec × Array DeclEntry) := #[]

  for p in opts.packages do
    let mut entries : Array DeclEntry := #[]
    for m in p.modules do
      let srcFile := opts.sourceMap.getD m.toString s!"{m}.lean"
      let modEntries ← extractModuleDecls env p.pkgName m srcFile
      entries := entries ++ modEntries
    pkgEntries := pkgEntries.push (p, entries)
    allEntries := allEntries ++ entries

  -- Undocumented public top-level non-theorem declarations (structures, classes, inductives, defs, abbrevs, opaques)
  let missingDecls := (allEntries.filter fun e =>
    !e.isProof && e.parent.isNone && e.docstring.isEmpty).qsort fun a b =>
      byteLt a.name b.name

  if let some wlPath := opts.writeAllowlistPath then
    let fp := System.FilePath.mk wlPath
    if let some par := fp.parent then IO.FS.createDirAll par
    let header := "# Existing undocumented public declarations allowlist (must only shrink over time).\n"
    let body := "\n".intercalate (missingDecls.toList.map (·.name))
    IO.FS.writeFile fp (header ++ body ++ (if body.isEmpty then "" else "\n"))
    IO.println s!"Wrote {missingDecls.size} allowlisted declaration(s) to {wlPath}"

  if opts.lintMode then
    let allowlist ← loadAllowlist (System.FilePath.mk opts.allowlistPath)
    let mut allowSet : Std.HashSet String := {}
    for a in allowlist do allowSet := allowSet.insert a
    let mut missingSet : Std.HashSet String := {}
    for d in missingDecls do missingSet := missingSet.insert d.name

    let newMissing := missingDecls.filter fun d => !allowSet.contains d.name
    let staleAllowed := allowlist.filter fun a => !missingSet.contains a

    let totalPublicApi := (allEntries.filter fun e => !e.isProof && e.parent.isNone).size
    let documentedApi := totalPublicApi - missingDecls.size
    IO.println s!"API docstring lint: {documentedApi}/{totalPublicApi} public declarations documented ({missingDecls.size} undocumented, {allowlist.size} allowlisted)"

    if !newMissing.isEmpty then
      IO.eprintln s!"FAIL: {newMissing.size} new undocumented public declaration(s) not in {opts.allowlistPath}:"
      for d in newMissing do
        IO.eprintln s!"  MISSING  {d.name} ({d.kind}) at {formatSource d.sourceFile d.sourceLine}"
      return 1

    if !staleAllowed.isEmpty then
      IO.eprintln s!"FAIL: {staleAllowed.size} stale allowlist entry(ies) now have docstrings or were removed; shrink {opts.allowlistPath}:"
      for s in staleAllowed do
        IO.eprintln s!"  STALE    {s}"
      return 1

    IO.println "PASS: API docstring lint clean (0 unallowed undocumented declarations, 0 stale allowlist entries)"
    return 0

  -- Emit docs/api/<Package>.md and docs/api/index.json
  let outDirFp := System.FilePath.mk opts.outDir
  IO.FS.createDirAll outDirFp

  let mut pkgMetaJson : Array Lean.Json := #[]
  for (p, entries) in pkgEntries do
    let md := renderPackageMarkdown p.pkgName p.modules entries
    let mdPath := outDirFp / s!"{p.pkgName}.md"
    IO.FS.writeFile mdPath md
    let apiCount := (entries.filter fun e => !e.isProof && e.parent.isNone).size
    let proofCount := (entries.filter (·.isProof)).size
    pkgMetaJson := pkgMetaJson.push <| Lean.Json.mkObj [
      ("name", .str p.pkgName),
      ("file", .str s!"{p.pkgName}.md"),
      ("modules", .arr (p.modules.map fun m => .str m.toString)),
      ("apiCount", .num apiCount),
      ("proofCount", .num proofCount),
      ("totalEntries", .num entries.size)
    ]
    IO.println s!"Generated {mdPath} ({apiCount} API decls, {proofCount} proofs, {entries.size} indexed entries)"

  let sortedAll := allEntries.qsort fun a b =>
    if a.name != b.name then byteLt a.name b.name
    else byteLt a.modName b.modName

  let indexJson := Lean.Json.mkObj [
    ("schema", .str "lakeport.api-docs-index/1"),
    ("generator", .str "tools/api-docs/GenApiDocs.lean"),
    ("packages", .arr pkgMetaJson),
    ("declarationCount", .num sortedAll.size),
    ("declarations", .arr (sortedAll.map declToJson))
  ]
  let idxPath := outDirFp / "index.json"
  IO.FS.writeFile idxPath (indexJson.pretty 2 ++ "\n")
  IO.println s!"Generated {idxPath} ({sortedAll.size} total entries)"
  return 0

end GenApiDocs

unsafe def main (args : List String) : IO UInt32 :=
  GenApiDocs.runMain args
