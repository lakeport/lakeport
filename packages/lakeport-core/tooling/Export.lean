import Lean

open Lean Elab Command Meta

private def strings (ns : Array Name) : Json :=
  toJson ((ns.map Name.toString).qsort (· < ·))

/-- Exact fully-qualified lookup; retrieval text is never evaluated as commands. -/
elab "#contract " symbol:str budget:num : command => do
  unless symbol.getString.contains '.' do
    logInfo (Json.compress (Json.mkObj [("symbol", toJson symbol.getString),
      ("status", toJson "qualified_name_required"), ("complete", toJson false)]))
    return
  let n := symbol.getString.toName
  let env ← getEnv
  let some ci := env.find? n | do
    logInfo (Json.compress (Json.mkObj [("symbol", toJson symbol.getString),
      ("status", toJson "unknown_symbol"), ("complete", toJson false)]))
    return
  let axioms ← collectAxioms n
  let typeText ← liftTermElabM do
    withOptions (fun _ => Options.empty.setBool `pp.all true) do
      return (← ppExpr ci.type).pretty
  let deps := ci.getUsedConstantsAsSet.toArray.qsort Name.quickLt
  let limit := budget.getNat
  let included := deps.extract 0 limit
  let omitted := deps.extract limit deps.size
  logInfo (Json.compress (Json.mkObj [
    ("symbol", toJson n.toString), ("status", toJson "found"),
    ("declarationKind", toJson (match ci with
      | .axiomInfo _ => "axiom" | .defnInfo _ => "definition"
      | .thmInfo _ => "theorem" | .opaqueInfo _ => "opaque"
      | .quotInfo _ => "quotient" | .inductInfo _ => "inductive"
      | .ctorInfo _ => "constructor" | .recInfo _ => "recursor")),
    ("declarationUnsafe", toJson ci.isUnsafe),
    ("definitionSafetyPartialFlag", toJson ci.isPartial),
    ("partialSourceStatus", toJson "unknown; compiled opaque may originate from partial source"),
    ("levelParameters", toJson (ci.levelParams.map Name.toString)),
    ("implementedBy", toJson ((Compiler.getImplementedBy? env n).map Name.toString)),
    ("valueExpr", toJson ((ci.value? true).map reprStr)),
    ("kernelReplayStatus", toJson "not_kernel_replayed_by_exporter"),
    ("type", toJson typeText), ("typeEncoding", toJson "Lean pp.all; no notation"),
    ("typeExpr", toJson (reprStr ci.type)),
    ("prettyTypeCompleteness", toJson "not_independently_checked; typeExpr is structural Expr representation"),
    ("dependencies", strings included), ("cutEdges", strings omitted),
    ("dependencyScope", toJson "Lean.getUsedConstantsAsSet: direct type/value constants plus structural constructor/recursor edges; not recursive closure"),
    ("dependencyClosureComplete", toJson false),
    ("directDependenciesComplete", toJson omitted.isEmpty),
    ("axioms", strings axioms), ("axiomsStatus", toJson "Lean.collectAxioms transitive"),
    ("sourceSpanStatus", toJson "unknown"),
    ("executableTrustStatus", toJson "unknown_transitive_execution_trust; local_flags_only"),
    ("environmentDigestStatus", toJson "not_computed")]))
