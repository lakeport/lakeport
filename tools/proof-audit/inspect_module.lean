import Lean

open Lean

private def jsonEscape (s : String) : String :=
  let s := s.replace "\\" "\\\\"
  let s := s.replace "\"" "\\\""
  let s := s.replace "\n" "\\n"
  let s := s.replace "\r" "\\r"
  let s := s.replace "\t" "\\t"
  s

private def jsonStr (s : String) : String :=
  "\"" ++ jsonEscape s ++ "\""

private def jsonStrArray (xs : Array String) : String :=
  "[" ++ String.intercalate "," (xs.toList.map jsonStr) ++ "]"

private def hasSubstr (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

private def isHelperDecl (n : Name) : Bool :=
  let s := n.toString
  s.endsWith "._proof_1" || hasSubstr s "._proof_" ||
  hasSubstr s ".match_" || hasSubstr s ".eq_" ||
  s.endsWith ".injEq" || s.endsWith ".sizeOf_spec" ||
  s.endsWith ".noConfusion" || s.endsWith ".noConfusionType" ||
  s.endsWith ".brecOn" || s.endsWith ".binductionOn" ||
  s.endsWith ".below" || s.endsWith ".ibelow" ||
  s.endsWith ".recOn" || s.endsWith ".casesOn" ||
  s.endsWith ".ctorIdx" || s.endsWith ".toCtorIdx" ||
  s.endsWith ".elim" || hasSubstr s "._sunfold" ||
  hasSubstr s "._unary" || hasSubstr s ".induct"

private def isStructPropProj (env : Environment) (cName : Name) (val : Expr) : Bool :=
  match cName with
  | .str parent _ =>
    match env.find? parent with
    | some (.inductInfo ind) =>
      if ind.ctors.length != 1 then
        false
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

private def classifyTheorem (env : Environment) (cName : Name) (val : Expr) : String :=
  if isHelperDecl cName then
    "compiler_helper"
  else if cName.toString.endsWith ".inj" then
    match cName with
    | .str parent _ =>
      match env.find? parent with
      | some (.ctorInfo _) => "ctor_inj"
      | _ => "user_theorem"
    | _ => "user_theorem"
  else if isStructPropProj env cName val then
    "struct_prop_proj"
  else
    "user_theorem"

/-- Collect axioms by directly walking kernel constant bodies with a shared memo table.
    Always uses `loadExts := false` (zero module initializers executed). -/
private partial def collectAxiomsRec (env : Environment) (c : Name) :
    StateM (NameMap (Array Name)) (Array Name) := do
  if let some axs := (← get).find? c then
    return axs
  modify fun m => m.insert c #[]
  let mut acc : NameSet := {}
  let mergeDeps (deps : Array Name) (acc : NameSet) : StateM (NameMap (Array Name)) NameSet := do
    let mut a := acc
    for d in deps do
      let dAxs ← collectAxiomsRec env d
      for ax in dAxs do
        a := a.insert ax
    return a
  match env.find? c with
  | some (.axiomInfo v) =>
    acc := acc.insert c
    acc ← mergeDeps v.type.getUsedConstants acc
  | some (.defnInfo v) =>
    acc ← mergeDeps v.type.getUsedConstants acc
    acc ← mergeDeps v.value.getUsedConstants acc
  | some (.thmInfo v) =>
    acc ← mergeDeps v.type.getUsedConstants acc
    acc ← mergeDeps v.value.getUsedConstants acc
  | some (.opaqueInfo v) =>
    acc ← mergeDeps v.type.getUsedConstants acc
    acc ← mergeDeps v.value.getUsedConstants acc
  | some (.ctorInfo v) =>
    acc ← mergeDeps v.type.getUsedConstants acc
  | some (.recInfo v) =>
    acc ← mergeDeps v.type.getUsedConstants acc
  | some (.inductInfo v) =>
    acc ← mergeDeps v.type.getUsedConstants acc
    acc ← mergeDeps v.ctors.toArray acc
  | _ => pure ()
  let res := acc.toArray.qsort Name.lt
  modify fun m => m.insert c res
  return res

private def ambiguousModulePart : Name → Bool
  | .anonymous => false
  | .str parent part =>
    part.isEmpty || part.contains '.' || part.contains '/' || part.contains '\\' || ambiguousModulePart parent
  | .num _ _ => true

private def inspectHeader (path : String) : IO Lean.Json := do
  let source ← IO.FS.readFile path
  let ctx := Lean.Parser.mkInputContext source path
  let (header, _, messages) ← Lean.Parser.parseHeader ctx
  if messages.hasErrors then
    throw <| IO.userError s!"official header parser rejected {path}"
  if let `(Lean.Parser.Module.header| $[module%$modTk?]? $[prelude]? $importsStx*) := header then
    let mut imports : Array Lean.Json := #[]
    for impStx in importsStx do
      if let `(Lean.Parser.Module.import| $[public]? $[meta]? import $[all]? $mod) := impStx then
        let id := mod.getId
        if id.isAnonymous || ambiguousModulePart id then
          throw <| IO.userError s!"ambiguous or unsupported module path in {path}"
        imports := imports.push (.str (id.toStringWithSep "." false))
      else
        throw <| IO.userError s!"unexpected official import syntax in {path}"
    return Lean.Json.mkObj [
      ("path", .str path), ("is_split_module", .bool modTk?.isSome),
      ("imports", .arr imports)]
  else
    throw <| IO.userError s!"unexpected official header syntax in {path}"

private def inspectHeaders (paths : List String) : IO UInt32 := do
  if paths.isEmpty then
    IO.eprintln "--headers requires source paths"
    return 2
  let mut rows : Array Lean.Json := #[]
  for path in paths do
    rows := rows.push (← inspectHeader path)
  IO.println (Lean.Json.mkObj [
    ("schema", .str "lakeport.proof-audit.headers/1"), ("headers", .arr rows)]).compress
  return 0

def main (args : List String) : IO UInt32 := do
  if args.head? == some "--headers" then
    return ← inspectHeaders args.tail
  if args.isEmpty then
    IO.eprintln "usage: inspect_module <ModuleName> [ModuleName ...]"
    return 2
  Lean.initSearchPath (← Lean.findSysroot)
  let modNames := args.toArray.map fun s => s.splitOn "." |>.foldl Name.str .anonymous
  let imports := modNames.map fun m => { module := m : Import }
  -- Strictly loadExts := false: NEVER executes module environment extension initializers
  -- level := OLeanLevel.private (default) loads private proof bodies without running initializers
  let env ← Lean.importModules imports {} (trustLevel := 0) (loadExts := false)
  let env := env.setExporting false
  IO.println "{"
  let mut firstMod := true
  let mut axCache : NameMap (Array Name) := {}
  for modName in modNames do
    let some modIdx := env.getModuleIdx? modName
      | do
        IO.eprintln s!"module not found in environment: {modName}"
        return 1
    let modData := env.header.moduleData[modIdx.toNat]!
    let mut thms : Array String := #[]
    let mut axioms : Array String := #[]
    let mut opaques : Array String := #[]
    let mut unsafeDefs : Array String := #[]
    let mut thmEntries : Array String := #[]
    for cName in modData.constNames do
      match env.find? cName with
      | some (.thmInfo v) =>
        let isPriv := isPrivateName cName
        let isHelper := isHelperDecl cName
        let helperKind := classifyTheorem env cName v.value
        let (axsRaw, nextCache) := (collectAxiomsRec env cName).run axCache
        axCache := nextCache
        let axs := axsRaw.map Name.toString
        let cStr := cName.toString
        thms := thms.push cStr
        let entry :=
          "{" ++
          "\"name\":" ++ jsonStr cStr ++ "," ++
          "\"private\":" ++ (if isPriv then "true" else "false") ++ "," ++
          "\"helper\":" ++ (if isHelper then "true" else "false") ++ "," ++
          "\"helper_kind\":" ++ jsonStr helperKind ++ "," ++
          "\"axioms\":" ++ jsonStrArray axs ++
          "}"
        thmEntries := thmEntries.push entry
      | some (.axiomInfo _) =>
        axioms := axioms.push cName.toString
      | some (.opaqueInfo _) =>
        opaques := opaques.push cName.toString
      | some (.defnInfo d) =>
        match d.safety with
        | .safe => pure ()
        | .unsafe => unsafeDefs := unsafeDefs.push (cName.toString ++ ":unsafe")
        | .partial => unsafeDefs := unsafeDefs.push (cName.toString ++ ":partial")
      | _ => pure ()
    if !firstMod then IO.println ","
    firstMod := false
    IO.print (jsonStr modName.toString ++ ":{")
    IO.print ("\"is_split_module\":" ++ (if modData.isModule then "true" else "false") ++ ",")
    IO.print ("\"imports\":" ++ jsonStrArray (modData.imports.map fun i => i.module.toStringWithSep "." false) ++ ",")
    IO.print ("\"theorems_count\":" ++ toString thms.size ++ ",")
    IO.print ("\"axioms_declared\":" ++ jsonStrArray axioms ++ ",")
    IO.print ("\"opaques_declared\":" ++ jsonStrArray opaques ++ ",")
    IO.print ("\"non_safe_defs\":" ++ jsonStrArray unsafeDefs ++ ",")
    IO.print ("\"theorems\":[" ++ String.intercalate "," thmEntries.toList ++ "]")
    IO.print "}"
  IO.println ""
  IO.println "}"
  return 0
