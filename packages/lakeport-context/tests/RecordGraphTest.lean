import Lakeport.Context.Graph

open Lean Lakeport.Context

private def vis (isAxiom : Bool) : Json := Json.mkObj [
  ("run", toJson "restricted"), ("moduleProvider", Codec.nameToJson `Test),
  ("moduleSystem", toJson false), ("loadedParts", toJson (["olean"] : List String)),
  ("bodyAvailable", toJson true),
  ("axiomClassification", toJson (if isAxiom then "genuine" else "not_axiom")),
  ("structuralExtras", toJson (#[] : Array Json))]

private def expect (ok : Bool) (message : String) : IO Unit :=
  if ok then pure () else throw (IO.userError message)

private def expectOk (x : Except String α) : IO α :=
  match x with
  | .ok v => pure v
  | .error e => throw (IO.userError e)

private def rejected (x : Except String α) : Bool :=
  match x with | .error _ => true | .ok _ => false

private def setField (j : Json) (k : String) (v : Json) : Except String Json := do
  let o ← j.getObj?
  return Json.mkObj (o.toList.map fun (key, value) =>
    (key, if key == k then v else value))

private def exactFrontier (source : Name) (kind : String) (to : Name)
    (reason : String) : Json := Json.mkObj [
  ("from", Codec.nameToJson source), ("kind", toJson kind),
  ("to", Codec.nameToJson to), ("reason", toJson reason),
  ("depth", toJson "0")]

private def frontierAt (source : Name) (kind : String) (to : Name)
    (reason : String) (depth : String) : Json := Json.mkObj [
  ("from", Codec.nameToJson source), ("kind", toJson kind),
  ("to", Codec.nameToJson to), ("reason", toJson reason),
  ("depth", toJson depth)]

private def executionEntry (n : Name) (replacement : Json) : Json := Json.mkObj [
  ("name", Codec.nameToJson n), ("replacement", replacement),
  ("externVariants", toJson (#[] : Array Json)), ("selectedExtern", Json.null),
  ("producingRun", toJson "recorded"),
  ("coveredKinds", toJson (["implementedBy", "extern"] : List String))]

private def extension (xs : Array Json) : Json := Json.mkObj [
  ("schema", toJson "lakeport.context.execution.v1"),
  ("coverage", toJson "recorded"),
  ("unsupportedKinds", toJson (["sourcePartial", "csimp", "init", "export", "noncomputable",
    "inline", "specialize", "builtins"] : List String)),
  ("callbackTargets", toJson "unknown"),
  ("foreignCorrespondence", toJson "unknown"),
  ("records", toJson xs), ("sourceBinding", toJson "unknown"),
  ("freshness", toJson "unknown"), ("kernelReplay", toJson "notPerformed"),
  ("logicalDependsOnExecution", toJson "unknown"), ("sorry", toJson "unknown")]

private def deep (i : Nat) : Name := Name.str `Test ("Deep" ++ toString i)
private def mkDef (n : Name) (value : Expr) : ConstantInfo := .defnInfo {
  name := n, levelParams := [], type := .sort .zero, value := value,
  hints := .regular 0, safety := .safe, all := [n] }

unsafe def main : IO Unit := do
  let quotientFamily : Array (Name × QuotKind) := #[
    (`Quot, .type), (`Quot.mk, .ctor), (`Quot.lift, .lift), (`Quot.ind, .ind)]
  for (own, qkind) in quotientFamily do
    let ci : ConstantInfo := .quotInfo {
      name := own, levelParams := [], type := .sort .zero, kind := qkind }
    let encoded ← expectOk (Record.encodeConstant ci (vis false) #[])
    expect ((Record.validate encoded.json encoded.strings).isOk)
      "quotient family record failed validation"
    let edges ← expectOk (encoded.json.getObjVal? "edges")
    let structuralJson ← expectOk (edges.getObjVal? "structural")
    let structural ← expectOk structuralJson.getArr?
    let others := quotientFamily.map (·.1) |>.filter (· != own)
    expect (structural.size == 3 &&
      others.all (fun n => structural.contains (Codec.nameToJson n)) &&
      !structural.contains (Codec.nameToJson own))
      "quotient family structural edges must be exactly the other three"
    let familyJson := quotientFamily.map (fun pair => Codec.nameToJson pair.1)
    let keyed ← familyJson.mapM fun j => do return (← expectOk (Canon.encode j), j)
    let allSorted := (keyed.qsort (fun a b => a.1 < b.1)).map (·.2)
    let forgedEdges ← expectOk (setField edges "structural" (toJson allSorted))
    let forged ← expectOk (setField encoded.json "edges" forgedEdges)
    let _ ← expectOk (Canon.hashJson "record" forged)
    expect (rejected (Record.validate forged encoded.strings))
      "resealed quotient self-edge accepted"
  let ax : ConstantInfo := .axiomInfo {
    name := `Test.A, levelParams := [], type := .sort .zero, isUnsafe := false }
  let th : ConstantInfo := .thmInfo {
    name := `Test.T, levelParams := [], type := .sort .zero,
    value := .const `Test.A [], all := [`Test.T] }
  let a ← expectOk (Record.encodeConstant ax (vis true) #[])
  let t ← expectOk (Record.encodeConstant th (vis false) #[])
  expect ((Record.validate a.json a.strings).isOk) "axiom record failed validation"
  expect ((Record.validate t.json t.strings).isOk) "theorem record failed validation"
  let direct := Record.directConstants (.proj `Test.Projection 0 (.const `Test.A []))
  expect (direct.contains `Test.A && direct.contains `Test.Projection) "projection dependency missing"
  let ra := (Canon.hashJson "record" a.json).toOption.get!
  let rt := (Canon.hashJson "record" t.json).toOption.get!
  let limits : Graph.Limits := {
    nodes := 10, edges := 10, depth := 10,
    inputBytes := 100000, outputBytes := 100000, wallMilliseconds := 1000 }
  let rows := #[(a.json, ra), (t.json, rt)]
  let meaning := (Graph.traverse rows #[`Test.T] .meaning limits).toOption.get!
  let audit := (Graph.traverse rows #[`Test.T] .proofAudit limits).toOption.get!
  expect ((meaning.getObjVal? "status").toOption.get! == toJson "complete") "meaning incomplete"
  expect ((audit.getObjVal? "status").toOption.get! == toJson "complete") "audit incomplete"
  expect ((meaning.getObjVal? "axioms").toOption.get! == Json.null)
    "meaning exposed an axiom set"
  expect ((audit.getObjVal? "axioms").toOption.get! != Json.null)
    "complete proof audit lost its axiom set"
  expect (((meaning.getObjVal? "records").toOption.get!.getArr?).toOption.get!.size == 1)
    "meaning followed theorem body"
  expect (((audit.getObjVal? "records").toOption.get!.getArr?).toOption.get!.size == 2)
    "proof audit skipped theorem body"
  let uncertainVis ← expectOk (setField (← expectOk (a.json.getObjVal? "visibility"))
    "axiomClassification" (toJson "unknown"))
  let uncertainA ← expectOk (setField a.json "visibility" uncertainVis)
  let uncertainAudit ← expectOk (Graph.traverse #[(uncertainA, ra), (t.json, rt)]
    #[`Test.T] .axioms limits)
  let uncertainFrontier ← expectOk ((← expectOk
    (uncertainAudit.getObjVal? "frontier")).getArr?)
  expect (uncertainFrontier.contains (exactFrontier `Test.T "body" `Test.A
    "axiom_classification_unknown"))
    "unknown axiom classification lost its incoming dependency tuple"
  let missing := (Graph.traverse rows #[`Test.Missing] .meaning limits).toOption.get!
  expect ((missing.getObjVal? "status").toOption.get! == toJson "retrievalMissing")
    "missing root claimed empty closure"
  let low : Graph.Limits := { limits with nodes := 0 }
  let bounded := (Graph.traverse rows #[`Test.T] .meaning low).toOption.get!
  expect ((bounded.getObjVal? "status").toOption.get! == toJson "boundedFailure")
    "zero node budget claimed success"
  expect ((bounded.getObjVal? "frontier").toOption.get! ==
    toJson (#[exactFrontier `Test.T "root" `Test.T "node_limit"] : Array Json))
    "zero-node frontier differs from hand oracle"
  let noEdges : Graph.Limits := { limits with edges := 0 }
  let edgeCut ← expectOk (Graph.traverse rows #[`Test.T] .meaning noEdges)
  expect ((edgeCut.getObjVal? "status").toOption.get! == toJson "incomplete")
    "admitted root with cut edges did not retain an incomplete diagnostic"
  expect ((edgeCut.getObjVal? "frontier").toOption.get! ==
    toJson (#[exactFrontier `Test.T "structural" `Test.T "edge_limit"] : Array Json))
    "zero-edge frontier differs from hand oracle"
  let zeroDepth : Graph.Limits := { limits with depth := 0 }
  let depthCut ← expectOk (Graph.traverse rows #[`Test.T] .axioms zeroDepth)
  expect ((depthCut.getObjVal? "frontier").toOption.get! ==
    toJson (#[exactFrontier `Test.T "body" `Test.A "depth_limit"] : Array Json))
    "zero-depth frontier differs from hand oracle"
  let axiomCut ← expectOk (Graph.traverse rows #[`Test.T] .axioms noEdges)
  expect ((axiomCut.getObjVal? "axioms").toOption.get! == Json.null)
    "incomplete axiom traversal published a partial set"
  let sid ← expectOk (t.json.getObjVal? "statementId")
  let hash := String.ofList (List.replicate 64 'a')
  let pin := Json.mkObj [("name", Codec.nameToJson `Test.T),
    ("artifactHash", toJson hash), ("statementId", sid)]
  let pinned ← expectOk (Graph.traverse rows #[`Test.T] .meaning limits Json.null
    (toJson (#[pin] : Array Json)))
  expect ((pinned.getObjVal? "status").toOption.get! ==
    toJson "completeModuloPinnedBoundary") "pinned boundary was ignored"
  let unrelatedPin := Json.mkObj [("name", Codec.nameToJson `Test.A),
    ("artifactHash", toJson hash), ("statementId", ← expectOk (a.json.getObjVal? "statementId"))]
  let unrelated ← expectOk (Graph.traverse rows #[`Test.T] .meaning limits Json.null
    (toJson (#[unrelatedPin] : Array Json)))
  expect ((unrelated.getObjVal? "status").toOption.get! == toJson "complete")
    "per-dimension unused pin rejected"
  let pinInAudit ← expectOk (Graph.traverse rows #[`Test.T] .proofAudit limits Json.null
    (toJson (#[unrelatedPin] : Array Json)))
  expect ((pinInAudit.getObjVal? "status").toOption.get! ==
    toJson "completeModuloPinnedBoundary")
    "pin used only in proof audit was not applied"
  let badPin ← expectOk (setField pin "statementId" (toJson (String.ofList (List.replicate 64 'b'))))
  expect ((Graph.traverse rows #[`Test.T] .meaning limits Json.null
    (toJson (#[badPin] : Array Json))) |> rejected) "forged boundary ID accepted"
  let hiddenVis ← expectOk (setField (← expectOk (t.json.getObjVal? "visibility"))
    "bodyAvailable" (toJson false))
  let hiddenVis ← expectOk (setField hiddenVis "axiomClassification" (toJson "unknown"))
  let hidden ← expectOk (setField t.json "body" Json.null)
  let hidden ← expectOk (setField hidden "bodyId" Json.null)
  let hidden ← expectOk (setField hidden "declId" Json.null)
  let hidden ← expectOk (setField hidden "visibility" hiddenVis)
  let hidden ← expectOk (setField hidden "edges" (Json.mkObj [
    ("type", toJson (#[] : Array Json)), ("body", toJson (#[] : Array Json)),
    ("structural", toJson (#[] : Array Json))]))
  expect ((Record.validate hidden t.strings).isOk) "bodyless diagnostic record rejected"
  let hiddenId ← expectOk (Canon.hashJson "record" hidden)
  let hiddenGraph ← expectOk (Graph.traverse #[(hidden, hiddenId)] #[`Test.T] .meaning limits)
  expect ((hiddenGraph.getObjVal? "status").toOption.get! == toJson "incomplete")
    "unavailable body claimed complete"
  let hiddenFrontier ← expectOk ((← expectOk (hiddenGraph.getObjVal? "frontier")).getArr?)
  expect (hiddenFrontier.any fun j =>
    (j.getObjVal? "reason").toOption == some (toJson "bodyUnavailable"))
    "missing body frontier absent"
  let unknownAudit ← expectOk (Graph.traverse #[(hidden, hiddenId)] #[`Test.T]
    .axioms limits)
  let unknownFrontier ← expectOk ((← expectOk (unknownAudit.getObjVal? "frontier")).getArr?)
  expect (unknownFrontier.contains (exactFrontier `Test.T "root" `Test.T
    "axiom_classification_unknown"))
    "unknown axiom classification lost its incoming root tuple"
  let other : ConstantInfo := .axiomInfo {
    name := `Test.Other, levelParams := [], type := .sort .zero, isUnsafe := false }
  let o ← expectOk (Record.encodeConstant other (vis true) #[])
  let ro ← expectOk (Canon.hashJson "record" o.json)
  let ext := extension #[executionEntry `Test.T (Codec.nameToJson `Test.Other),
    executionEntry `Test.A Json.null, executionEntry `Test.Other Json.null]
  let ex ← expectOk (Graph.traverse (rows.push (o.json, ro)) #[`Test.T]
    .execution limits ext)
  let exRecords ← expectOk ((← expectOk (ex.getObjVal? "records")).getArr?)
  expect (exRecords.size == 3) "replacement target not reached"
  let cVariant := Json.arr #[toJson "standard", Codec.nameToJson `c, toJson "symbol"]
  let wrongSelection ← expectOk (setField (executionEntry `Test.T Json.null)
    "externVariants" (toJson (#[cVariant] : Array Json)))
  let wrongExtension := extension #[wrongSelection]
  expect ((Graph.traverse rows #[`Test.T] .execution limits wrongExtension) |> rejected)
    "forged selected extern accepted"
  let selected ← expectOk (setField wrongSelection "selectedExtern" cVariant)
  let selectedExtension := extension #[selected]
  let _ ← expectOk (Graph.traverse rows #[`Test.T] .execution limits selectedExtension)
  expect ((Graph.traverse rows #[`Test.T] .execution limits
    (Json.mkObj [("schema", toJson "bad")])) |> rejected) "unknown extension accepted"
  let reducedKinds := toJson (["body", "structural"] : List String)
  expect ((Graph.traverse rows #[`Test.T] .meaning limits Json.null Json.null
    reducedKinds) |> rejected) "required edge kind omitted"
  let mut chain : Array (Json × String) := #[]
  let root ← expectOk (Record.encodeConstant (mkDef `Test.Root (.const (deep 1) []))
    (vis false) #[])
  chain := chain.push (root.json, ← expectOk (Canon.hashJson "record" root.json))
  for i in [1:11] do
    let value := if i == 1 then
      Expr.app (.const (deep 2) []) (.const `Test.Shallow [])
    else if i == 10 then Expr.lit (.natVal 0)
    else Expr.const (deep (i + 1)) []
    let e ← expectOk (Record.encodeConstant (mkDef (deep i) value) (vis false) #[])
    chain := chain.push (e.json, ← expectOk (Canon.hashJson "record" e.json))
  let shallow ← expectOk (Record.encodeConstant (.axiomInfo {
    name := `Test.Shallow, levelParams := [], type := .sort .zero,
    isUnsafe := false }) (vis true) #[])
  chain := chain.push (shallow.json, ← expectOk (Canon.hashJson "record" shallow.json))
  let short : Graph.Limits := { limits with nodes := 4, edges := 100, depth := 20 }
  let bfs ← expectOk (Graph.traverse chain #[`Test.Root] .meaning short)
  let reached ← expectOk ((← expectOk (bfs.getObjVal? "records")).getArr?)
  expect (reached.size == 4) "node admission count wrong"
  expect (reached.any fun pair =>
    match pair.getArr? with
    | .ok p => p[0]? == some (Codec.nameToJson `Test.Shallow)
    | .error _ => false) "depth-2 target was skipped for deeper chain"
  let root2 ← expectOk (Record.encodeConstant
    (mkDef `Test.Root2 (.app (.const (deep 1) []) (.const `Test.Shallow [])))
    (vis false) #[])
  let rows2 := chain.push (root2.json, ← expectOk (Canon.hashJson "record" root2.json))
  let edgeTight : Graph.Limits := { limits with nodes := 20, edges := 3, depth := 20 }
  let levelCut ← expectOk (Graph.traverse rows2 #[`Test.Root2] .meaning edgeTight)
  let beforeCut ← expectOk ((← expectOk (levelCut.getObjVal? "records")).getArr?)
  expect (beforeCut.any fun pair =>
    match pair.getArr? with
    | .ok p => p[0]? == some (Codec.nameToJson `Test.Shallow)
    | .error _ => false) "edge cut skipped a sibling at the admitted depth"
  let cutFrontier ← expectOk ((← expectOk (levelCut.getObjVal? "frontier")).getArr?)
  expect (!cutFrontier.isEmpty && cutFrontier.all (fun j =>
    (j.getObjVal? "reason").toOption == some (toJson "edge_limit")))
    "sticky edge cut did not retain the full frontier"
  let sticky ← expectOk (Graph.traverse rows2 #[`Test.Root2] .meaning edgeTight)
  let stickyFrontier ← expectOk ((← expectOk (sticky.getObjVal? "frontier")).getArr?)
  let expectedSticky := #[
    frontierAt (deep 1) "body" (deep 2) "edge_limit" "1",
    frontierAt (deep 1) "body" `Test.Shallow "edge_limit" "1",
    frontierAt (deep 1) "structural" (deep 1) "edge_limit" "1"]
  expect (stickyFrontier.size == expectedSticky.size &&
    expectedSticky.all stickyFrontier.contains)
    "sticky edge cut frontier tuples differ from hand oracle"
  IO.println "record-graph-focused-pass"
