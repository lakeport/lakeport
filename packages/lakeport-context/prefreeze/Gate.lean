import Lean
open Lean

namespace PrefreezeGate

def nameJ : Name → Json
  | .anonymous => Json.arr #[toJson "anonymous"]
  | .str p s => Json.arr #[toJson "str", nameJ p, toJson s]
  | .num p n => Json.arr #[toJson "num", nameJ p, toJson (toString n)]

def namesJ (s : NameSet) : Json :=
  toJson ((s.toArray.qsort Name.lt).map nameJ)

structure Walk where
  visited : NameSet := {}
  axioms : NameSet := {}
  frontier : NameSet := {}
  defs : NameSet := {}
  structures : NameSet := {}
  queue : Array Name := #[]

def enqueueExpr (w : Walk) (e : Expr) : Walk :=
  { w with queue := w.queue ++ e.getUsedConstants }

/-- Independent declaration walk. Axiom mode follows proof and opaque values;
    statement mode stops there, but follows definitions and kernel structure. -/
def walk (env : Environment) (root : Name) (statement : Bool) : Walk := Id.run do
  let mut w : Walk := { queue := #[root] }
  let mut pos := 0
  while pos < w.queue.size do
    let n := w.queue[pos]!
    pos := pos + 1
    if w.visited.contains n then continue
    w := { w with visited := w.visited.insert n }
    let some ci := env.checked.get.find? n
      | w := { w with frontier := w.frontier.insert n }; continue
    w := enqueueExpr w ci.type
    match ci with
    | .axiomInfo _ => w := { w with axioms := w.axioms.insert n }
    | .defnInfo v =>
      w := { w with defs := w.defs.insert n }
      w := enqueueExpr w v.value
    | .thmInfo v =>
      if !statement then w := enqueueExpr w v.value
    | .opaqueInfo v =>
      if !statement then w := enqueueExpr w v.value
    | .inductInfo v =>
      w := { w with structures := w.structures.insert n }
      w := { w with queue := w.queue ++ v.all.toArray ++ v.ctors.toArray }
    | .ctorInfo v =>
      w := { w with structures := w.structures.insert n }
      w := { w with queue := w.queue.push v.induct }
    | .recInfo v =>
      w := { w with structures := w.structures.insert n }
      w := { w with queue := w.queue ++ v.all.toArray }
      for rule in v.rules do
        w := enqueueExpr w rule.rhs
        w := { w with queue := w.queue.push rule.ctor }
    | .quotInfo _ => w := { w with structures := w.structures.insert n }
  return w

instance : MonadEnv (ReaderT Environment Id) where
  getEnv := read
  modifyEnv _ := pure ()

def report (privateEnv metadataEnv : Environment) (root : Name) : Json := Id.run do
  if (privateEnv.find? root).isNone then
    return Json.mkObj [("root", nameJ root), ("status", toJson "unknown_symbol")]
  let a := walk privateEnv root false
  let s := walk privateEnv root true
  let recorded := (collectAxioms root : ReaderT Environment Id (Array Name)) metadataEnv
  let recordedSet := recorded.foldl (fun acc n => acc.insert n) ({} : NameSet)
  let equal := a.axioms.toArray.all recordedSet.contains &&
    recordedSet.toArray.all a.axioms.contains
  let status := if !a.frontier.isEmpty || !s.frontier.isEmpty then "incomplete"
    else if !equal then "disagreement" else "pass"
  return Json.mkObj [
    ("root", nameJ root), ("status", toJson status),
    ("independentAxioms", namesJ a.axioms),
    ("recordedAxioms", namesJ recordedSet),
    ("axiomFrontier", namesJ a.frontier),
    ("axiomVisited", toJson a.visited.size),
    ("statementFrontier", namesJ s.frontier),
    ("statementClosureSize", toJson s.visited.size),
    ("statementDefinitions", toJson s.defs.size),
    ("statementStructural", toJson s.structures.size),
    ("statementAxioms", namesJ s.axioms),
    ("replacement", toJson ((Compiler.getImplementedBy? metadataEnv root).map nameJ)),
    ("extern", toJson ((getExternAttrData? metadataEnv root).map (fun d => d.entries.length)))]

unsafe def main : IO Unit := do
  initSearchPath (← findSysroot)
  -- The metadata comparison needs extension initialization; this is trusted import execution.
  let mods := #[{module := `Fixture}]
  let privateEnv ← importModules mods {} (loadExts := false) (level := .private)
  enableInitializersExecution
  let metadataEnv ← importModules mods {} (loadExts := true) (level := .private)
  let exportedEnv ← importModules mods {} (loadExts := false) (level := .exported)
  let fixtureRoots := #[`PrefreezeFixture.bodySubject, `PrefreezeFixture.typeSubject,
    `PrefreezeFixture.privateSubject, `PrefreezeFixture.mutualSubject,
    `PrefreezeFixture.viaSeven, `PrefreezeFixture.logicalSeven,
    `PrefreezeFixture.unrelated, `PrefreezeFixture.opaqueSubject,
    `PrefreezeFixture.sorrySubject, `PrefreezeFixture.externalAdd,
    `PrefreezeFixture.partialSubject,
    `PrefreezeFixture.absent]
  let fixture ← fixtureRoots.mapM (fun n => pure (report privateEnv metadataEnv n))
  IO.println (Json.mkObj [("group", toJson "fixture"), ("records", toJson fixture)]).compress
  let bodyName := `PrefreezeFixture.bodySubject
  let exportedStub := match exportedEnv.find? bodyName, privateEnv.find? bodyName with
    | some (.axiomInfo _), some (.defnInfo _) => true
    | _, _ => false
  IO.println (Json.mkObj [("group", toJson "visibility"),
    ("exportedBodySubjectIsHiddenStub", toJson exportedStub),
    ("privateBodySubjectAvailable", toJson ((privateEnv.find? bodyName).bind (·.value? true) |>.isSome))]).compress
  let coreMods := #[{module := `Lakeport.Core.Transition}]
  let corePrivate ← importModules coreMods {} (loadExts := false) (level := .private)
  enableInitializersExecution
  let coreMeta ← importModules coreMods {} (loadExts := true) (level := .private)
  let coreRoots := #[`Lakeport.publishChecked, `Lakeport.publish_rejected_atomic,
    `Lakeport.publish_accepted_valid, `Lakeport.publish_accepted_exact_tree,
    `Lakeport.receiveDecoded, `ViewApi.View.valid]
  let core ← coreRoots.mapM (fun n => pure (report corePrivate coreMeta n))
  IO.println (Json.mkObj [("group", toJson "core"), ("records", toJson core)]).compress

end PrefreezeGate

unsafe def main : IO Unit := PrefreezeGate.main
