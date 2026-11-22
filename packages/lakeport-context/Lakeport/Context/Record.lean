import Lean.Declaration
import Lean.Data.Json.FromToJson.Basic
import Lean.Data.NameMap.Basic
import Lakeport.Context.Codec
import Lakeport.Context.Canon

namespace Lakeport.Context.Record
open Lean

private def obj := Json.mkObj
private def ns (xs : List Name) : Json := toJson (xs.map Codec.nameToJson)
private def nat (n : Nat) : Json := toJson (toString n)

private def union (a b : NameSet) : NameSet :=
  b.toArray.foldl (fun s n => s.insert n) a

/-- Independent iterative Expr walk. Pointer identity is only a visited-node
    optimization; no semantic equality or metadata erasure is used. -/
private unsafe def scan (root : Expr) : NameSet × NameSet := Id.run do
  let mut stack := #[root]
  let mut seen : Array Expr := #[]
  let mut constants : NameSet := {}
  let mut literals : NameSet := {}
  while !stack.isEmpty do
    let e := stack.back!
    stack := stack.pop
    if seen.any (fun x => ptrEq x e) then continue
    seen := seen.push e
    match e with
    | .const n _ => constants := constants.insert n
    | .lit (.natVal _) => literals := literals.insert `Nat
    | .lit (.strVal _) => literals := literals.insert `String
    | .app f a => stack := (stack.push a).push f
    | .lam _ t b _ | .forallE _ t b _ => stack := (stack.push b).push t
    | .letE _ t v b _ => stack := ((stack.push b).push v).push t
    | .mdata _ b => stack := stack.push b
    | .proj n _ b =>
        constants := constants.insert n
        stack := stack.push b
    | _ => pure ()
  return (constants, literals)

unsafe def directConstants (e : Expr) : NameSet := (scan e).1
private unsafe def literalDependencies (e : Expr) : NameSet := (scan e).2

private def addNames (s : NameSet) (xs : List Name) : NameSet :=
  xs.foldl (fun a n => a.insert n) s

private def quotientOthers (own : Name) : List Name :=
  ([`Quot, `Quot.mk, `Quot.lift, `Quot.ind] : List Name).filter (· != own)

private def sortNames (s : NameSet) : Except String Json := do
  let keyed ← s.toArray.mapM fun n => do
    let j := Codec.nameToJson n
    return (← Canon.encode j, j)
  return toJson ((keyed.qsort (fun a b => a.1 < b.1)).map (·.2))

private def mergeStrings (a b : Array (String × String)) : Except String (Array (String × String)) := do
  let mut out := a
  for (h, v) in b do
    match out.find? (fun x => x.1 == h) with
    | some x => if x.2 != v then throw s!"string hash collision: {h}"
    | none => out := out.push (h, v)
  return out.qsort (fun x y => x.1 < y.1)

private unsafe def encodeValue (e : Expr) : Except String Codec.Encoded := Codec.encodeExpr e

private unsafe def bodyAndStrings (ci : ConstantInfo) : Except String (Json × Array (String × String)) := do
  match ci with
  | .axiomInfo v => return (obj [("kind", toJson "axiom"),
      ("fields", obj [("isUnsafe", toJson v.isUnsafe)])], #[])
  | .defnInfo v =>
      let x ← encodeValue v.value
      let hints := match v.hints with
        | .opaque => toJson (["opaque"] : List String)
        | .abbrev => toJson (["abbrev"] : List String)
        | .regular h => Json.arr #[toJson "regular", nat h.toNat]
      let safety := match v.safety with
        | .safe => "safe" | .unsafe => "unsafe" | .partial => "partial"
      return (obj [("kind", toJson "def"), ("fields", obj [
        ("value", x.json), ("hints", hints), ("safety", toJson safety),
        ("all", ns v.all)])], x.strings)
  | .thmInfo v =>
      let x ← encodeValue v.value
      return (obj [("kind", toJson "theorem"), ("fields", obj [
        ("value", x.json), ("all", ns v.all)])], x.strings)
  | .opaqueInfo v =>
      let x ← encodeValue v.value
      return (obj [("kind", toJson "opaque"), ("fields", obj [
        ("value", x.json), ("isUnsafe", toJson v.isUnsafe),
        ("all", ns v.all)])], x.strings)
  | .inductInfo v => return (obj [("kind", toJson "inductive"), ("fields", obj [
      ("numParams", nat v.numParams), ("numIndices", nat v.numIndices),
      ("all", ns v.all), ("ctors", ns v.ctors), ("numNested", nat v.numNested),
      ("isRec", toJson v.isRec), ("isUnsafe", toJson v.isUnsafe),
      ("isReflexive", toJson v.isReflexive)])], #[])
  | .ctorInfo v => return (obj [("kind", toJson "constructor"), ("fields", obj [
      ("induct", Codec.nameToJson v.induct), ("cidx", nat v.cidx),
      ("numParams", nat v.numParams), ("numFields", nat v.numFields),
      ("isUnsafe", toJson v.isUnsafe)])], #[])
  | .recInfo v =>
      let mut entries := #[]
      let mut strings := #[]
      for rule in v.rules do
        let x ← encodeValue rule.rhs
        strings ← mergeStrings strings x.strings
        entries := entries.push (obj [("ctor", Codec.nameToJson rule.ctor),
          ("nfields", nat rule.nfields), ("rhs", x.json)])
      return (obj [("kind", toJson "recursor"), ("fields", obj [
        ("all", ns v.all), ("numParams", nat v.numParams),
        ("numIndices", nat v.numIndices), ("numMotives", nat v.numMotives),
        ("numMinors", nat v.numMinors), ("rules", toJson entries),
        ("k", toJson v.k), ("isUnsafe", toJson v.isUnsafe)])], strings)
  | .quotInfo v =>
      let kind := match v.kind with
        | .type => "type" | .ctor => "ctor" | .lift => "lift" | .ind => "ind"
      return (obj [("kind", toJson "quotient"),
        ("fields", obj [("kind", toJson kind)])], #[])

private unsafe def structural (ci : ConstantInfo) (extra : Array Name) : NameSet := Id.run do
  let mut s := union (addNames {} extra.toList) (literalDependencies ci.type)
  match ci with
  | .defnInfo v => s := union (addNames s v.all) (literalDependencies v.value)
  | .thmInfo v => s := union (addNames s v.all) (literalDependencies v.value)
  | .opaqueInfo v => s := union (addNames s v.all) (literalDependencies v.value)
  | .inductInfo v => s := addNames (addNames s v.all) v.ctors
  | .ctorInfo v => s := s.insert v.induct
  | .recInfo v =>
      s := addNames s v.all
      for rule in v.rules do
        s := (union (union s (directConstants rule.rhs))
          (literalDependencies rule.rhs)).insert rule.ctor
  | .quotInfo _ => s := addNames s (quotientOthers ci.name)
  | .axiomInfo _ => pure ()
  return s

private unsafe def bodyConstants (ci : ConstantInfo) : NameSet :=
  match ci with
  | .defnInfo v => directConstants v.value
  | .thmInfo v => directConstants v.value
  | .opaqueInfo v => directConstants v.value
  | _ => {}

unsafe def encodeConstant (ci : ConstantInfo) (visibility : Json)
    (extraStructural : Array Name) : Except String Codec.Encoded := do
  let declaredExtras ← visibility.getObjVal? "structuralExtras"
  if declaredExtras != (← sortNames (addNames {} extraStructural.toList)) then
    throw "visibility structural extras mismatch"
  let type ← Codec.encodeExpr ci.type
  let (body, bodyStrings) ← bodyAndStrings ci
  let strings ← mergeStrings type.strings bodyStrings
  let statement := obj [("name", Codec.nameToJson ci.name),
    ("universes", ns ci.levelParams), ("type", type.json)]
  let statementId ← Canon.hashJson "statement" statement
  let bodyId ← Canon.hashJson "body" body
  let declId ← Canon.hashJson "declaration"
    (obj [("statementId", toJson statementId), ("bodyId", toJson bodyId)])
  let edges := obj [("type", ← sortNames (directConstants ci.type)),
    ("body", ← sortNames (bodyConstants ci)),
    ("structural", ← sortNames (structural ci extraStructural))]
  let record := obj [("schema", toJson "lakeport.context.record.v1"),
    ("name", Codec.nameToJson ci.name), ("statement", statement),
    ("statementId", toJson statementId), ("body", body),
    ("bodyId", toJson bodyId), ("declId", toJson declId),
    ("visibility", visibility), ("edges", edges)]
  return { json := record, strings := strings }


private def field (j : Json) (k : String) : Except String Json := j.getObjVal? k
private def str (j : Json) : Except String String := j.getStr?
private def names (j : Json) : Except String (List Name) := do
  return (← (← j.getArr?).mapM Codec.nameFromJson).toList
private unsafe def expr (j : Json) (strings : Array (String × String))
    (params : List Name) : Except String Expr :=
  Codec.decodeExprFromBundle j strings params

private def exactFields (j : Json) (ks : List String) : Except String Unit := do
  let o ← j.getObj?
  if o.size != ks.length then throw "unexpected object field"
  for k in ks do
    if (o.get? k).isNone then throw s!"missing field: {k}"

private unsafe def payloadEdges (declName : Name) (body : Json) (strings : Array (String × String))
    (params : List Name) : Except String (NameSet × NameSet) := do
  if body == Json.null then return ({}, {})
  exactFields body ["kind", "fields"]
  let k ← str (← field body "kind")
  let f ← field body "fields"
  let mut b : NameSet := {}
  let mut s : NameSet := {}
  match k with
  | "axiom" =>
      exactFields f ["isUnsafe"]
      let _ ← (← field f "isUnsafe").getBool?
  | "def" =>
      exactFields f ["value", "hints", "safety", "all"]
      let value ← expr (← field f "value") strings params
      b := directConstants value
      s := union s (literalDependencies value)
      s := addNames s (← names (← field f "all"))
      let safety ← str (← field f "safety")
      if !(#["safe", "unsafe", "partial"]).contains safety then throw "invalid definition safety"
      let hints ← (← field f "hints").getArr?
      if hints.size == 0 || hints.size > 2 then throw "invalid hints"
      let h ← str hints[0]!
      if h == "regular" then
        if hints.size != 2 then throw "regular hint missing height"
        let n ← Canon.natString (← str hints[1]!)
        if n >= 4294967296 then throw "hint height overflow"
      else if !(#["opaque", "abbrev"]).contains h || hints.size != 1 then
        throw "invalid hints"
  | "theorem" =>
      exactFields f ["value", "all"]
      let value ← expr (← field f "value") strings params
      b := directConstants value
      s := union s (literalDependencies value)
      s := addNames s (← names (← field f "all"))
  | "opaque" =>
      exactFields f ["value", "isUnsafe", "all"]
      let value ← expr (← field f "value") strings params
      b := directConstants value
      s := union s (literalDependencies value)
      let _ ← (← field f "isUnsafe").getBool?
      s := addNames s (← names (← field f "all"))
  | "inductive" =>
      exactFields f ["numParams", "numIndices", "all", "ctors", "numNested",
        "isRec", "isUnsafe", "isReflexive"]
      for key in ["numParams", "numIndices", "numNested"] do
        let _ ← Canon.natString (← str (← field f key))
      for key in ["isRec", "isUnsafe", "isReflexive"] do
        let _ ← (← field f key).getBool?
      s := addNames (addNames s (← names (← field f "all"))) (← names (← field f "ctors"))
  | "constructor" =>
      exactFields f ["induct", "cidx", "numParams", "numFields", "isUnsafe"]
      s := s.insert (← Codec.nameFromJson (← field f "induct"))
      for key in ["cidx", "numParams", "numFields"] do
        let _ ← Canon.natString (← str (← field f key))
      let _ ← (← field f "isUnsafe").getBool?
  | "recursor" =>
      exactFields f ["all", "numParams", "numIndices", "numMotives",
        "numMinors", "rules", "k", "isUnsafe"]
      s := addNames s (← names (← field f "all"))
      for key in ["numParams", "numIndices", "numMotives", "numMinors"] do
        let _ ← Canon.natString (← str (← field f key))
      for key in ["k", "isUnsafe"] do
        let _ ← (← field f key).getBool?
      for rule in (← (← field f "rules").getArr?) do
        exactFields rule ["ctor", "nfields", "rhs"]
        s := s.insert (← Codec.nameFromJson (← field rule "ctor"))
        let _ ← Canon.natString (← str (← field rule "nfields"))
        let rhs ← expr (← field rule "rhs") strings params
        s := union (union s (directConstants rhs)) (literalDependencies rhs)
  | "quotient" =>
      exactFields f ["kind"]
      let q ← str (← field f "kind")
      if !(#["type", "ctor", "lift", "ind"]).contains q then throw "invalid quotient kind"
      let own := match q with
        | "type" => `Quot | "ctor" => `Quot.mk
        | "lift" => `Quot.lift | _ => `Quot.ind
      if declName != own then throw "quotient kind/name mismatch"
      s := addNames s (quotientOthers own)
  | _ => throw s!"unknown body kind: {k}"
  return (b, s)

/-- Intrinsic direct edges from decoded expressions. Environment-derived reverse
    structural associations are separately evidenced by the importer. -/
unsafe def extractEdges (json : Json) (strings : Array (String × String)) : Except String Json := do
  let statement ← field json "statement"
  exactFields statement ["name", "universes", "type"]
  let params ← names (← field statement "universes")
  let typeExpr ← expr (← field statement "type") strings params
  let declName ← Codec.nameFromJson (← field statement "name")
  let (body, structural) ← payloadEdges declName (← field json "body") strings params
  return obj [("type", ← sortNames (directConstants typeExpr)),
    ("body", ← sortNames body),
    ("structural", ← sortNames (union structural (literalDependencies typeExpr)))]

private def edgeNames (j : Json) (key : String) : Except String NameSet := do
  let ns ← names (← field j key)
  let set := addNames {} ns
  if (← sortNames set) != (← field j key) then throw s!"noncanonical {key} edges"
  return set

/-- Offline schema, identity, codec and intrinsic edge validation. -/
unsafe def validate (json : Json) (strings : Array (String × String)) : Except String Unit := do
  exactFields json ["schema", "name", "statement", "statementId", "body",
    "bodyId", "declId", "visibility", "edges"]
  if (← str (← field json "schema")) != "lakeport.context.record.v1" then
    throw "record schema mismatch"
  let statement ← field json "statement"
  exactFields statement ["name", "universes", "type"]
  let n ← Codec.nameFromJson (← field json "name")
  if (← Codec.nameFromJson (← field statement "name")) != n then throw "statement name mismatch"
  let _ ← names (← field statement "universes")
  let sid ← Canon.hashJson "statement" statement
  if (← str (← field json "statementId")) != sid then throw "statement ID mismatch"
  let body ← field json "body"
  let visibility ← field json "visibility"
  exactFields visibility ["run", "moduleProvider", "moduleSystem", "loadedParts",
    "bodyAvailable", "axiomClassification", "structuralExtras"]
  let run ← str (← field visibility "run")
  if run != "restricted" && run != "recorded" then
    throw "invalid record producing run"
  let _ ← Codec.nameFromJson (← field visibility "moduleProvider")
  let moduleSystem ← (← field visibility "moduleSystem").getBool?
  let loadedParts ← field visibility "loadedParts"
  let expectedParts := if moduleSystem then
    toJson (["olean", "olean.server", "olean.private"] : List String)
    else toJson (["olean"] : List String)
  if loadedParts != expectedParts then throw "invalid loaded module parts"
  let declaredExtras ← edgeNames visibility "structuralExtras"
  let axClass ← str (← field visibility "axiomClassification")
  if !(#["genuine", "stub", "unknown", "not_axiom"]).contains axClass then
    throw "unknown axiom classification"
  let available ← (← field visibility "bodyAvailable").getBool?
  if body == Json.null then
    if available then throw "body marked available but absent"
    if axClass != "stub" && axClass != "unknown" then
      throw "bodyless declaration has unsupported axiom classification"
    if (← field json "bodyId") != Json.null || (← field json "declId") != Json.null then
      throw "missing body has identity"
  else
    if !available then throw "body present but marked unavailable"
    let bid ← Canon.hashJson "body" body
    if (← str (← field json "bodyId")) != bid then throw "body ID mismatch"
    let did ← Canon.hashJson "declaration"
      (obj [("statementId", toJson sid), ("bodyId", toJson bid)])
    if (← str (← field json "declId")) != did then throw "declaration ID mismatch"
    let kind ← str (← field body "kind")
    if (kind == "axiom") != (axClass == "genuine") then
      throw "axiom classification inconsistent with complete body"
  let intrinsic ← extractEdges json strings
  let stored ← field json "edges"
  exactFields stored ["type", "body", "structural"]
  if (← field stored "type") != (← field intrinsic "type") then throw "type edges mismatch"
  if (← field stored "body") != (← field intrinsic "body") then throw "body edges mismatch"
  let mandatory ← edgeNames intrinsic "structural"
  let actual ← edgeNames stored "structural"
  if (← sortNames actual) != (← sortNames (union mandatory declaredExtras)) then
    throw "structural edges mismatch"

end Lakeport.Context.Record
