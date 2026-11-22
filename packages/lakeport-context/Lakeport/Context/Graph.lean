import Lakeport.Context.Record

namespace Lakeport.Context.Graph
open Lean

inductive Dimension where
  | meaning | axioms | proofAudit | execution
  deriving BEq, Inhabited

def Dimension.label : Dimension → String
  | .meaning => "meaning"
  | .axioms => "axioms"
  | .proofAudit => "proofAudit"
  | .execution => "execution"

structure Limits where
  nodes : Nat
  edges : Nat
  depth : Nat
  inputBytes : Nat
  outputBytes : Nat
  wallMilliseconds : Nat
  deriving Inhabited

private def obj := Json.mkObj
private def jn (n : Nat) : Json := toJson (toString n)
private def nameKey (n : Name) : Except String String :=
  Canon.encode (Codec.nameToJson n)

private def namesFrom (j : Json) : Except String (Array Name) := do
  (← j.getArr?).mapM Codec.nameFromJson

private structure Todo where
  source : Name
  kind : String
  target : Name
  depth : Nat
  deriving Inhabited

private def todoKey (t : Todo) : Except String (Nat × String) := do
  return (t.depth, s!"{← nameKey t.target}\u0000{← nameKey t.source}\u0000{t.kind}")

private def sortedTodo (xs : Array Todo) : Except String (Array Todo) := do
  let keyed ← xs.mapM fun t => do return (← todoKey t, t)
  return (keyed.qsort (fun a b => a.1.1 < b.1.1 ||
    (a.1.1 == b.1.1 && a.1.2 < b.1.2))).map (·.2)

private def frontierJ (t : Todo) (reason : String) : Json := obj [
  ("from", Codec.nameToJson t.source), ("kind", toJson t.kind),
  ("to", Codec.nameToJson t.target), ("reason", toJson reason),
  ("depth", jn (if t.kind == "root" then 0 else t.depth - 1))]

private def unavailableBodyJ (n : Name) (depth : Nat) : Json := obj [
  ("from", Codec.nameToJson n), ("kind", toJson "body"),
  ("to", Json.null), ("reason", toJson "bodyUnavailable"),
  ("depth", jn depth)]

private def unavailableJ (n : Name) (kind reason : String) (depth : Nat) : Json := obj [
  ("from", Codec.nameToJson n), ("kind", toJson kind),
  ("to", Json.null), ("reason", toJson reason), ("depth", jn depth)]

private def sortedJson (xs : Array Json) : Except String (Array Json) := do
  let keyed ← xs.mapM fun x => do return (← Canon.encode x, x)
  return (keyed.qsort (fun a b => a.1 < b.1)).map (·.2)

private def recordName (r : Json) : Except String Name := do
  Codec.nameFromJson (← r.getObjVal? "name")

private def kind (r : Json) : Except String (Option String) := do
  let body ← r.getObjVal? "body"
  if body == Json.null then return none
  return some (← (← body.getObjVal? "kind").getStr?)

private def edges (r : Json) (d : Dimension) : Except String (Array (String × Name)) := do
  let e ← r.getObjVal? "edges"
  let mut out := #[]
  if d != .execution then
    for n in (← namesFrom (← e.getObjVal? "type")) do out := out.push ("type", n)
  for n in (← namesFrom (← e.getObjVal? "structural")) do out := out.push ("structural", n)
  if d != .meaning || (← kind r) == some "def" then
    for n in (← namesFrom (← e.getObjVal? "body")) do out := out.push ("body", n)
  return out

private def classification (r : Json) : Except String String := do
  (← (← r.getObjVal? "visibility").getObjVal? "axiomClassification").getStr?

private def exactFields (j : Json) (ks : List String) : Except String Unit := do
  let o ← j.getObj?
  if o.size != ks.length then throw "unexpected graph metadata field"
  for k in ks do
    if (o.get? k).isNone then throw s!"missing graph metadata field: {k}"

private def isHash (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c =>
    ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f'))

private def boundaryName (j : Json) : Except String Name := do
  exactFields j ["name", "artifactHash", "statementId"]
  let n ← Codec.nameFromJson (← j.getObjVal? "name")
  let h ← (← j.getObjVal? "artifactHash").getStr?
  let sid ← (← j.getObjVal? "statementId").getStr?
  if !isHash h || !isHash sid then throw "invalid pinned boundary hash"
  return n

private def externBackend (j : Json) : Except String Name := do
  let a ← j.getArr?
  if a.isEmpty then throw "empty extern entry"
  let tag ← a[0]!.getStr?
  match tag with
  | "opaque" =>
    if a.size != 1 then throw "invalid opaque extern entry"
    return `all
  | "adhoc" =>
    if a.size != 2 then throw "invalid adhoc extern entry"
    Codec.nameFromJson a[1]!
  | "inline" | "standard" =>
    if a.size != 3 then throw "invalid extern entry fields"
    let n ← Codec.nameFromJson a[1]!
    let _ ← a[2]!.getStr?
    return n
  | _ => throw "unknown extern entry tag"

private def executionIndex (extension : Json) (backend : String) : Except String (NameMap Json) := do
  exactFields extension ["schema", "coverage", "unsupportedKinds", "callbackTargets",
    "foreignCorrespondence", "records", "sourceBinding", "freshness",
    "kernelReplay", "logicalDependsOnExecution", "sorry"]
  if backend != "c" && backend != "llvm" then throw "unsupported backend"
  if (← (← extension.getObjVal? "schema").getStr?) != "lakeport.context.execution.v1" then
    throw "execution extension schema mismatch"
  let coverage ← (← extension.getObjVal? "coverage").getStr?
  if coverage != "unknown" && coverage != "recorded" then throw "invalid execution coverage"
  let expectedKinds := toJson (["sourcePartial", "csimp", "init", "export", "noncomputable",
    "inline", "specialize", "builtins"] : List String)
  if (← extension.getObjVal? "unsupportedKinds") != expectedKinds then
    throw "unsupported kind list differs from v1"
  for k in ["callbackTargets", "foreignCorrespondence", "sourceBinding", "freshness",
    "logicalDependsOnExecution", "sorry"] do
    if (← (← extension.getObjVal? k).getStr?) != "unknown" then
      throw s!"unsupported execution claim: {k}"
  if (← (← extension.getObjVal? "kernelReplay").getStr?) != "notPerformed" then
    throw "unsupported kernel replay claim"
  let mut index : NameMap Json := {}
  let records ← (← extension.getObjVal? "records").getArr?
  if coverage == "unknown" && !records.isEmpty then
    throw "unknown execution coverage carries records"
  for r in records do
    exactFields r ["name", "replacement", "externVariants", "selectedExtern",
      "producingRun", "coveredKinds"]
    let rn ← Codec.nameFromJson (← r.getObjVal? "name")
    if index.contains rn then throw "duplicate execution record"
    if (← (← r.getObjVal? "producingRun").getStr?) != "recorded" then
      throw "invalid execution producing run"
    if (← r.getObjVal? "coveredKinds") !=
        toJson (["implementedBy", "extern"] : List String) then
      throw "invalid execution covered kinds"
    let replacement ← r.getObjVal? "replacement"
    if replacement != Json.null then let _ ← Codec.nameFromJson replacement
    let variants ← r.getObjVal? "externVariants"
    let entries ← if variants == Json.null then pure (#[] : Array Json) else variants.getArr?
    let selected ← r.getObjVal? "selectedExtern"
    let mut expected := Json.null
    for entry in entries do
      let entryBackend ← externBackend entry
      if expected == Json.null && (entryBackend == `all || entryBackend ==
          Name.str .anonymous backend) then expected := entry
    if selected != expected then throw "selected extern differs from ordered backend choice"
    index := index.insert rn r
  return index

private def validateEdgeKinds (j : Json) (d : Dimension) : Except String Unit := do
  if j == Json.null then return
  let selected ← (← j.getArr?).mapM (·.getStr?)
  let allowed := #["type", "body", "structural", "replacement", "foreign"]
  if selected.toList.eraseDups.length != selected.size then throw "duplicate edge kind"
  if selected != (selected.qsort (· < ·)) then throw "edge kinds not sorted"
  for k in selected do
    if !allowed.contains k then throw "unknown edge kind"
  let required := if d == .execution then
    #["body", "structural", "replacement", "foreign"]
  else #["type", "body", "structural"]
  for k in required do
    if !selected.contains k then throw s!"required edge kind omitted: {k}"

/-- Offline deterministic BFS. Input records are immutable `(record,recordId)` pairs
    already validated by Record; missing targets and budget cuts remain explicit. -/
def traverse (records : Array (Json × String)) (roots : Array Name)
    (dimension : Dimension) (limits : Limits) (execution : Json := Json.null)
    (boundaries : Json := Json.null) (edgeKinds : Json := Json.null)
    (backend : String := "c") : Except String Json := do
  validateEdgeKinds edgeKinds dimension
  let rootKeys ← roots.mapM nameKey
  if rootKeys.toList.eraseDups.length != roots.size then throw "duplicate root"
  let keyedRoots ← roots.mapM fun n => do return (← nameKey n, n)
  let sortedRoots := (keyedRoots.qsort (fun a b => a.1 < b.1)).map (·.2)
  let pins ← if boundaries == Json.null then pure (#[] : Array Json) else boundaries.getArr?
  let mut pinNames : NameSet := {}
  for p in pins do
    let n ← boundaryName p
    if pinNames.contains n then throw "duplicate pinned boundary"
    pinNames := pinNames.insert n
  let execIndex ← if execution == Json.null then pure ({} : NameMap Json)
    else executionIndex execution backend
  let mut queue := sortedRoots.map fun n => { source := n, kind := "root", target := n, depth := 0 : Todo }
  let mut visited : NameSet := {}
  let mut entries : Array Json := #[]
  let mut frontier : Array Json := #[]
  let mut actualAxioms : Array Json := #[]
  let mut appliedBoundaries : Array Json := #[]
  let mut appliedNames : NameSet := {}
  let mut foreign : Array Json := #[]
  let mut edgeCount := 0
  let mut missingRoot := false
  let mut boundedRoot := false
  let mut cutReason : Option String := none
  while !queue.isEmpty do
    queue ← sortedTodo queue
    let level := queue[0]!.depth
    let current := queue.filter (fun t => t.depth == level)
    queue := queue.filter (fun t => t.depth != level)
    let mut admitted : Array (Todo × Json) := #[]
    -- Admit the entire level before expanding any member of that level.
    -- Repeated incoming edges share one admission, but missing/cut edges remain
    -- separate frontier tuples.
    for t in current do
      if visited.contains t.target then continue
      if let some reason := cutReason then
        frontier := frontier.push (frontierJ t reason)
        continue
      if visited.size >= limits.nodes then
        frontier := frontier.push (frontierJ t "node_limit")
        cutReason := some "node_limit"
        if t.kind == "root" then boundedRoot := true
        continue
      if t.depth > limits.depth then
        frontier := frontier.push (frontierJ t "depth_limit")
        if t.kind == "root" then boundedRoot := true
        continue
      let some (r, recordId) := records.find? (fun x =>
        match recordName x.1 with
        | .ok n => n == t.target
        | .error _ => false)
        | frontier := frontier.push (frontierJ t "missing_record")
          if t.kind == "root" then missingRoot := true
          continue
      visited := visited.insert t.target
      entries := entries.push (Json.arr #[Codec.nameToJson t.target, toJson recordId])
      if pinNames.contains t.target then
        let some pin := pins.find? (fun p =>
          (boundaryName p).toOption == some t.target)
          | throw "pinned boundary lookup failed"
        if (← (← pin.getObjVal? "statementId").getStr?) !=
            (← (← r.getObjVal? "statementId").getStr?) then
          throw "pinned boundary statement ID mismatch"
        appliedBoundaries := appliedBoundaries.push pin
        appliedNames := appliedNames.insert t.target
      else admitted := admitted.push (t, r)
    for (t, r) in admitted do
      if (← kind r).isNone then
        frontier := frontier.push (unavailableBodyJ t.target t.depth)
      if dimension == .axioms || dimension == .proofAudit then
        let c ← classification r
        if c == "genuine" then actualAxioms := actualAxioms.push (Codec.nameToJson t.target)
        else if c == "stub" || c == "unknown" then
          frontier := frontier.push (frontierJ t "axiom_classification_unknown")
      let mut extraEdges : Array (String × Name) := #[]
      if dimension == .execution then
        if execution == Json.null then
          frontier := frontier.push (unavailableJ t.target "execution"
            "executionExtensionUnavailable" t.depth)
        else
          match execIndex.find? t.target with
          | none => frontier := frontier.push (unavailableJ t.target "execution"
            "executionMetadataMissing" t.depth)
          | some er =>
            let replacement ← er.getObjVal? "replacement"
            if replacement != Json.null then
              let target ← Codec.nameFromJson replacement
              extraEdges := extraEdges.push ("replacement", target)
            let variants ← er.getObjVal? "externVariants"
            let selected ← er.getObjVal? "selectedExtern"
            foreign := foreign.push <| Json.arr #[Codec.nameToJson t.target, variants, selected]
            let coverage ← (← execution.getObjVal? "coverage").getStr?
            if coverage == "unknown" then
              frontier := frontier.push (unavailableJ t.target "execution"
                "executionCoverageUnknown" t.depth)
      for (edgeKind, target) in ((← edges r dimension) ++ extraEdges) do
        let next := { source := t.target, kind := edgeKind, target := target, depth := t.depth + 1 : Todo }
        if let some reason := cutReason then
          frontier := frontier.push (frontierJ next reason)
        else if edgeCount >= limits.edges then
          frontier := frontier.push (frontierJ next "edge_limit")
          cutReason := some "edge_limit"
        else
          edgeCount := edgeCount + 1
          queue := queue.push next
  if dimension == .execution && execution != Json.null then
    for root in sortedRoots do
      frontier := frontier.push (unavailableJ root "execution" "executionUncertainty" 0)
  let entriesSorted ← sortedJson entries
  let frontierSorted ← sortedJson frontier
  let actualAxiomsSorted ← sortedJson actualAxioms
  let appliedBoundariesSorted ← sortedJson appliedBoundaries
  let foreignSorted ← sortedJson foreign
  let rootsJ := toJson (sortedRoots.map Codec.nameToJson)
  let payload := obj [("ruleVersion", toJson "lakeport.context.graph.v1"),
    ("dimension", toJson dimension.label), ("roots", rootsJ),
    ("records", toJson entriesSorted), ("frontier", toJson frontierSorted),
    ("boundaries", toJson appliedBoundariesSorted)]
  let closureId ← Canon.hashJson "closure" payload
  let status := if missingRoot then "retrievalMissing"
    else if boundedRoot then "boundedFailure"
    else if frontierSorted.isEmpty && !appliedBoundariesSorted.isEmpty then "completeModuloPinnedBoundary"
    else if frontierSorted.isEmpty then "complete" else "incomplete"
  return obj [("schema", toJson "lakeport.context.dimension.v1"),
    ("dimension", toJson dimension.label), ("roots", rootsJ),
    ("records", toJson entriesSorted), ("frontier", toJson frontierSorted),
    ("boundaries", toJson appliedBoundariesSorted),
    ("axioms", if (dimension == .axioms || dimension == .proofAudit) &&
      frontierSorted.isEmpty && status == "complete" then toJson actualAxiomsSorted else Json.null),
    ("foreign", if dimension == .execution then toJson foreignSorted else Json.null),
    ("status", toJson status), ("closureId", toJson closureId),
    ("visitedNodes", jn visited.size), ("traversedEdges", jn edgeCount)]

end Lakeport.Context.Graph
