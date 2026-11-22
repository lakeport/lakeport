import Lean.Data.Json.Parser
import Init.System.IO

/- Independent offline consumer. This module imports JSON and IO only; it never imports
   Lakeport exporter, Lean environment, or artifact loader modules. -/
namespace ContextConsumer
open Lean

def reject (s : String) : IO α := throw (IO.userError s)
def require (b : Bool) (s : String) : IO Unit := unless b do reject s

def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48+n) else Char.ofNat (87+n)

def emit (a : ByteArray) (s : String) : ByteArray := a ++ s.toUTF8

def emitQuoted (a : ByteArray) (s : String) : ByteArray := Id.run do
  let mut out := a.push 34
  for c in s.toList do
    if c == '"' then out := emit out "\\\""
    else if c == '\\' then out := emit out "\\\\"
    else if c.toNat < 32 then
      out := emit out ("\\u00" ++ String.singleton (hexDigit (c.toNat / 16)) ++
        String.singleton (hexDigit (c.toNat % 16)))
    else out := emit out (String.singleton c)
  return out.push 34

partial def encode (j : Json) (a : ByteArray := ByteArray.empty) : ByteArray := Id.run do
  match j with
  | .null => return emit a "null"
  | .bool true => return emit a "true"
  | .bool false => return emit a "false"
  | .str s => return emitQuoted a s
  | .num _ => return emit a "#INVALID-NUMBER#"
  | .arr xs =>
    let mut out := a.push 91
    let mut first := true
    for x in xs do
      if !first then out := out.push 44
      first := false
      out := encode x out
    return out.push 93
  | .obj o =>
    let mut out := a.push 123
    let mut first := true
    for (k,v) in o.toList do
      if !first then out := out.push 44
      first := false
      out := emitQuoted out k
      out := out.push 58
      out := encode v out
    return out.push 125

def canonical (j : Json) : String := String.fromUTF8! (encode j)

partial def noNumbers : Json → Bool
  | .num _ => false
  | .arr a => a.all noNumbers
  | .obj o => o.toList.all (fun (_,v) => noNumbers v)
  | _ => true

def whitespace (c : Char) : Bool := c == ' ' || c == '\n' || c == '\r' || c == '\t'

partial def skipSpace (a : Array Char) (i : Nat) : Nat :=
  if i < a.size && whitespace a[i]! then skipSpace a (i+1) else i

partial def scanStringEnd (a : Array Char) (i : Nat) : Nat :=
  if i >= a.size then i else
  if a[i]! == '"' then i+1 else
  if a[i]! == '\\' then scanStringEnd a (i+2) else scanStringEnd a (i+1)

partial def scanPrimitiveEnd (a : Array Char) (i : Nat) : Nat :=
  if i >= a.size || a[i]! == ',' || a[i]! == ']' || a[i]! == '}' || whitespace a[i]! then i
  else scanPrimitiveEnd a (i+1)

partial def scanKeys (a : Array Char) (start : Nat) : IO Nat := do
  let i := skipSpace a start
  if i >= a.size then reject "request ended unexpectedly"
  if a[i]! == '{' then
    let mut pos := skipSpace a (i+1)
    let mut keys : Array String := #[]
    if pos < a.size && a[pos]! == '}' then return pos+1
    repeat
      require (pos < a.size && a[pos]! == '"') "object key expected"
      let stop := scanStringEnd a (pos+1)
      let token := String.ofList ((a.extract pos stop).toList)
      let .ok (.str key) := Json.parse token | reject "invalid object key"
      require (!keys.contains key) s!"duplicate JSON key: {key}"
      keys := keys.push key
      pos := skipSpace a stop
      require (pos < a.size && a[pos]! == ':') "object colon expected"
      pos ← scanKeys a (pos+1)
      pos := skipSpace a pos
      if pos < a.size && a[pos]! == '}' then return pos+1
      require (pos < a.size && a[pos]! == ',') "object comma expected"
      pos := skipSpace a (pos+1)
  else if a[i]! == '[' then
    let mut pos := skipSpace a (i+1)
    if pos < a.size && a[pos]! == ']' then return pos+1
    repeat
      pos ← scanKeys a pos
      pos := skipSpace a pos
      if pos < a.size && a[pos]! == ']' then return pos+1
      require (pos < a.size && a[pos]! == ',') "array comma expected"
      pos := skipSpace a (pos+1)
  else if a[i]! == '"' then return scanStringEnd a (i+1)
  else return scanPrimitiveEnd a i

def parseCanonical (s : String) (label : String) : IO Json := do
  let .ok j := Json.parse s | reject s!"{label}: invalid JSON"
  require (noNumbers j) s!"{label}: JSON number forbidden"
  require (canonical j == s) s!"{label}: noncanonical JSON or duplicate key"
  return j

def field (j : Json) (k : String) : IO Json :=
  match j.getObjVal? k with
  | .ok v => pure v
  | .error _ => reject s!"missing field {k}"

def str (j : Json) : IO String :=
  match j.getStr? with
  | .ok s => pure s
  | .error _ => reject "string required"

def arr (j : Json) : IO (Array Json) :=
  match j.getArr? with
  | .ok a => pure a
  | .error _ => reject "array required"

def objectKeys (j : Json) : IO (List String) :=
  match j.getObj? with
  | .ok o => pure (o.toList.map Prod.fst)
  | .error _ => reject "object required"

def exactKeys (j : Json) (ks : List String) : IO Unit := do
  let got ← objectKeys j
  require (got == ks.mergeSort (· ≤ ·)) s!"unexpected fields: {got}"

def hex64 (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c => c >= '0' && c <= '9' || c >= 'a' && c <= 'f')

def rawHash (p : System.FilePath) : IO String := do
  let out ← IO.Process.output {cmd := "/usr/bin/sha256sum", args := #[p.toString], inheritEnv := false}
  require (out.exitCode == 0) s!"sha256sum failed: {p}"
  let h := (out.stdout.splitOn " ").head!
  require (hex64 h) "sha256sum malformed output"
  return h

def hashBytes (s : String) : IO String :=
  IO.FS.withTempFile fun handle path => do
    handle.write s.toUTF8
    handle.flush
    rawHash path

def tagged (tag : String) (j : Json) : IO String :=
  hashBytes ("lakeport.context.v1/" ++ tag ++ "\n" ++ canonical j)

def readCanonical (p : System.FilePath) : IO Json := do
  let bytes ← IO.FS.readBinFile p
  let some s := String.fromUTF8? bytes | reject s!"invalid UTF-8: {p}"
  parseCanonical s p.toString

def decNat (s : String) : IO Nat := do
  require (s == "0" || (s.length > 0 && s.toList.head! >= '1' && s.toList.head! <= '9' &&
    s.toList.all (fun c => c >= '0' && c <= '9'))) "noncanonical Nat"
  let some n := s.toNat? | reject "Nat overflow or invalid"
  return n

def safeRel (s : String) : Bool :=
  !s.startsWith "/" && !s.contains '\\' && !(s.splitOn "/").any (fun x => x == "" || x == "." || x == "..")

def expectedFilePath (s : String) : Bool :=
  let xs := s.splitOn "/"
  match xs with
  | ["records", n] => n.endsWith ".json" && hex64 (n.dropEnd 5).toString
  | ["strings", n] => hex64 n
  | ["dimensions", n] => ["meaning.json","axioms.json","proofAudit.json","execution.json"].contains n
  | ["ext", "execution.v1.json"] => true
  | _ => false

def arity (a : Array Json) (n : Nat) (tag : String) : IO Unit :=
  require (a.size == n) s!"{tag}: wrong arity"

def natJson (j : Json) : IO Nat := do decNat (← str j)

partial def validName (j : Json) : IO Unit := do
  let a ← arr j
  unless !a.isEmpty do reject "empty Name"
  let tag ← str a[0]!
  match tag with
  | "anonymous" => arity a 1 tag
  | "str" =>
    arity a 3 tag
    validName a[1]!
    let _ ← str a[2]!
  | "num" =>
    arity a 3 tag
    validName a[1]!
    let _ ← natJson a[2]!
  | _ => reject "unknown Name constructor"

partial def validRawSubstring (j : Json) : IO Unit := do
  let a ← arr j
  arity a 3 "RawSubstring"
  require (hex64 (← str a[0]!)) "RawSubstring hash"
  let _ ← natJson a[1]!
  let _ ← natJson a[2]!

partial def validSource (j : Json) : IO Unit := do
  let a ← arr j
  unless !a.isEmpty do reject "empty SourceInfo"
  let tag ← str a[0]!
  match tag with
  | "none" => arity a 1 tag
  | "synthetic" =>
    arity a 4 tag
    let _ ← natJson a[1]!
    let _ ← natJson a[2]!
    require (a[3]! == Json.bool true || a[3]! == Json.bool false) "synthetic bool"
  | "original" =>
    arity a 5 tag
    validRawSubstring a[1]!
    let _ ← natJson a[2]!
    validRawSubstring a[3]!
    let _ ← natJson a[4]!
  | _ => reject "unknown SourceInfo constructor"

mutual
partial def validData (j : Json) : IO Unit := do
  let a ← arr j
  unless !a.isEmpty do reject "empty DataValue"
  let tag ← str a[0]!
  match tag with
  | "string" => arity a 2 tag; let _ ← str a[1]!
  | "bool" => arity a 2 tag; require (a[1]! == Json.bool true || a[1]! == Json.bool false) "bool required"
  | "name" => arity a 2 tag; validName a[1]!
  | "nat" => arity a 2 tag; let _ ← natJson a[1]!
  | "int" =>
    arity a 2 tag
    let s ← str a[1]!
    let t := if s.startsWith "-" then (s.drop 1).toString else s
    let _ ← decNat t
    require (s != "-0") "negative zero"
  | "syntax" => arity a 2 tag; validSyntax a[1]!
  | _ => reject "unknown DataValue constructor"

partial def validSyntax (j : Json) : IO Unit := do
  let a ← arr j
  unless !a.isEmpty do reject "empty Syntax"
  let tag ← str a[0]!
  match tag with
  | "missing" => arity a 1 tag
  | "node" =>
    arity a 4 tag
    validSource a[1]!
    validName a[2]!
    for child in (← arr a[3]!) do validSyntax child
  | "atom" =>
    arity a 3 tag
    validSource a[1]!
    let _ ← str a[2]!
  | "ident" =>
    arity a 5 tag
    validSource a[1]!
    validRawSubstring a[2]!
    validName a[3]!
    for p in (← arr a[4]!) do
      let q ← arr p
      unless !q.isEmpty do reject "empty Preresolved"
      let kind ← str q[0]!
      if kind == "namespace" then
        arity q 2 kind
        validName q[1]!
      else if kind == "decl" then
        arity q 3 kind
        validName q[1]!
        for x in (← arr q[2]!) do let _ ← str x
      else reject "unknown Preresolved constructor"
  | _ => reject "unknown Syntax constructor"

end

def checkedRef (j : Json) (bound : Nat) : IO Nat := do
  let n ← natJson j
  require (n < bound) "DAG reference is not a back-reference"
  return n

def levelChildren (a : Array Json) : IO (Array Json) := do
  let tag ← str a[0]!
  match tag with
  | "zero" => arity a 1 tag; return #[]
  | "succ" => arity a 2 tag; return #[a[1]!]
  | "max" | "imax" => arity a 3 tag; return #[a[1]!,a[2]!]
  | "param" => arity a 2 tag; return #[]
  | _ => reject "unknown Level constructor"

def exprChildren (a : Array Json) : IO (Array Json) := do
  let tag ← str a[0]!
  match tag with
  | "app" => return #[a[1]!,a[2]!]
  | "lam" | "forall" => return #[a[2]!,a[3]!]
  | "let" => return #[a[2]!,a[3]!,a[4]!]
  | "mdata" => return #[a[2]!]
  | "proj" => return #[a[3]!]
  | _ => return #[]

partial def dfsTable (nodes : Array Json) (i : Nat) (isLevel : Bool)
    (seen order : Array Nat) : IO (Array Nat × Array Nat) := do
  if seen.contains i then return (seen, order)
  let mut visited := seen
  let mut postorder := order
  let a ← arr nodes[i]!
  let children ← if isLevel then levelChildren a else exprChildren a
  for r in children do
    let child ← checkedRef r i
    let (newSeen,newOrder) ← dfsTable nodes child isLevel visited postorder
    visited := newSeen
    postorder := newOrder
  visited := visited.push i
  postorder := postorder.push i
  return (visited, postorder)

def validateExpr (expr : Json) (universes : Array Json) : IO Unit := do
  exactKeys expr ["levels","nodes","root"]
  let levels ← arr (← field expr "levels")
  let nodes ← arr (← field expr "nodes")
  require (!nodes.isEmpty) "empty expression DAG"
  let root ← natJson (← field expr "root")
  require (root + 1 == nodes.size) "expression root is not last node"
  let mut levelStarts : Array Nat := #[]
  let mut levelCanon : Array String := #[]
  for i in [:levels.size] do
    let a ← arr levels[i]!
    require (!a.isEmpty) "empty level node"
    let tag ← str a[0]!
    let children ← levelChildren a
    for r in children do let _ ← checkedRef r i
    if tag == "param" then
      validName a[1]!
      require (universes.contains a[1]!) "undeclared universe parameter"
    let c := canonical levels[i]!
    require (!levelCanon.contains c) "duplicate level node"
    levelCanon := levelCanon.push c
  let mut ranges : Array Nat := #[]
  let mut exprCanon : Array String := #[]
  for i in [:nodes.size] do
    let a ← arr nodes[i]!
    require (!a.isEmpty) "empty expression node"
    let tag ← str a[0]!
    let mut loose := 0
    match tag with
    | "bvar" =>
      arity a 2 tag
      loose := (← natJson a[1]!) + 1
    | "sort" =>
      arity a 2 tag
      levelStarts := levelStarts.push (← checkedRef a[1]! levels.size)
    | "const" =>
      arity a 3 tag
      validName a[1]!
      for r in (← arr a[2]!) do levelStarts := levelStarts.push (← checkedRef r levels.size)
    | "app" =>
      arity a 3 tag
      let x ← checkedRef a[1]! i
      let y ← checkedRef a[2]! i
      loose := max ranges[x]! ranges[y]!
    | "lam" | "forall" =>
      arity a 5 tag
      validName a[1]!
      let t ← checkedRef a[2]! i
      let b ← checkedRef a[3]! i
      require (["default","implicit","strictImplicit","instImplicit"].contains (← str a[4]!)) "unknown binder info"
      loose := max ranges[t]! (ranges[b]! - 1)
    | "let" =>
      arity a 6 tag
      validName a[1]!
      let t ← checkedRef a[2]! i
      let v ← checkedRef a[3]! i
      let b ← checkedRef a[4]! i
      require (a[5]! == Json.bool true || a[5]! == Json.bool false) "let nondep bool"
      loose := max ranges[t]! (max ranges[v]! (ranges[b]! - 1))
    | "nat" => arity a 2 tag; let _ ← natJson a[1]!
    | "string" => arity a 2 tag; let _ ← str a[1]!
    | "mdata" =>
      arity a 3 tag
      for pair in (← arr a[1]!) do
        let p ← arr pair
        arity p 2 "metadata pair"
        validName p[0]!
        validData p[1]!
      let e ← checkedRef a[2]! i
      loose := ranges[e]!
    | "proj" =>
      arity a 4 tag
      validName a[1]!
      let _ ← natJson a[2]!
      let e ← checkedRef a[3]! i
      loose := ranges[e]!
    | _ => reject "unknown expression node constructor"
    let c := canonical nodes[i]!
    require (!exprCanon.contains c) "duplicate expression node"
    exprCanon := exprCanon.push c
    ranges := ranges.push loose
  require (ranges[root]! == 0) "out-of-scope bound variable"
  let (_, order) ← dfsTable nodes root false #[] #[]
  require (order.toList == (List.range nodes.size)) "expression DAG unreachable or noncanonical postorder"
  let mut lvSeen : Array Nat := #[]
  let mut lvOrder : Array Nat := #[]
  for r in levelStarts do
    let (seen,order) ← dfsTable levels r true lvSeen lvOrder
    lvSeen := seen
    lvOrder := order
  require (lvSeen.size == levels.size) "unreachable level node"
  require (lvOrder.toList == List.range levels.size) "level DAG noncanonical postorder"

def nameSet (xs : Array Json) : List String :=
  ((xs.toList.map canonical).eraseDups).mergeSort (· ≤ ·)

def exprRefs (expr : Json) : IO (Array Json × Array Json) := do
  let nodes ← arr (← field expr "nodes")
  let mut direct : Array Json := #[]
  let mut literal : Array Json := #[]
  for node in nodes do
    let fields ← arr node
    if fields.isEmpty then reject "empty expression node"
    let tag ← str fields[0]!
    if tag == "const" || tag == "proj" then
      unless fields.size >= 2 do reject "short constant/projection node"
      direct := direct.push fields[1]!
    if tag == "nat" then
      literal := literal.push (Json.arr #[Json.str "str",Json.arr #[Json.str "anonymous"],Json.str "Nat"])
    if tag == "string" then
      literal := literal.push (Json.arr #[Json.str "str",Json.arr #[Json.str "anonymous"],Json.str "String"])
  return (direct, literal)

partial def bodyExprRefs (j : Json) : IO (Array Json × Array Json) := do
  match j with
  | .obj o =>
    let keys := o.toList.map Prod.fst
    if keys == ["levels","nodes","root"] then return (← exprRefs j)
    let mut direct : Array Json := #[]
    let mut literals : Array Json := #[]
    for (_, v) in o.toList do
      let (d,l) ← bodyExprRefs v
      direct := direct ++ d
      literals := literals ++ l
    return (direct, literals)
  | .arr a =>
    let mut direct : Array Json := #[]
    let mut literals : Array Json := #[]
    for v in a do
      let (d,l) ← bodyExprRefs v
      direct := direct ++ d
      literals := literals ++ l
    return (direct, literals)
  | _ => return (#[], #[])

def arrayOrEmpty (j : Json) : Array Json :=
  match j with | .arr a => a | _ => #[]

def intrinsicStructural (rec : Json) : IO (Array Json) := do
  let statement ← field rec "statement"
  let (_, typeLiterals) ← exprRefs (← field statement "type")
  let body ← field rec "body"
  if body.isNull then return typeLiterals
  let fields ← field body "fields"
  let kind ← str (← field body "kind")
  let (_, bodyLiterals) ← bodyExprRefs fields
  let mut result := typeLiterals ++ bodyLiterals
  if ["def","theorem","opaque","inductive","recursor"].contains kind then
    result := result ++ arrayOrEmpty (fields.getObjValD "all")
  if kind == "inductive" then
    result := result ++ arrayOrEmpty (fields.getObjValD "ctors")
  if kind == "constructor" then
    let parent ← field fields "induct"
    result := result.push parent
  if kind == "recursor" then
    for rule in (← arr (← field fields "rules")) do
      result := result.push (← field rule "ctor")
      let (rhsDirect, _) ← bodyExprRefs (← field rule "rhs")
      result := result ++ rhsDirect
  if kind == "quotient" then
    let base := Json.arr #[Json.str "str", Json.arr #[Json.str "anonymous"], Json.str "Quot"]
    let family := #[base,
      Json.arr #[Json.str "str", base, Json.str "mk"],
      Json.arr #[Json.str "str", base, Json.str "lift"],
      Json.arr #[Json.str "str", base, Json.str "ind"]]
    let self ← field rec "name"
    for member in family do
      if member != self then result := result.push member
  return result

def pairNameId (record : Json) (fname : String) : IO Unit := do
  exactKeys record ["schema","name","statement","statementId","body","bodyId","declId","visibility","edges"]
  require ((← str (← field record "schema")) == "lakeport.context.record.v1") "unknown record schema"
  let name := ← field record "name"
  let nameId ← tagged "name" name
  require (fname == "records/" ++ nameId ++ ".json") "record filename/name mismatch"
  let statement := ← field record "statement"
  exactKeys statement ["name","universes","type"]
  require ((← field statement "name") == name) "statement Name mismatch"
  validName name
  let universes ← arr (← field statement "universes")
  for u in universes do validName u
  let universeTexts := universes.toList.map canonical
  require (universeTexts.eraseDups == universeTexts) "duplicate universe parameter"
  validateExpr (← field statement "type") universes
  let statementId ← tagged "statement" statement
  require ((← str (← field record "statementId")) == statementId) "statement ID mismatch"
  let body := ← field record "body"
  let bodyId := ← field record "bodyId"
  let declId := ← field record "declId"
  if body.isNull then
    require (bodyId.isNull && declId.isNull) "missing body with IDs"
  else
    exactKeys body ["kind","fields"]
    let kind ← str (← field body "kind")
    let fields ← field body "fields"
    let requiredFields := match kind with
      | "axiom" => ["isUnsafe"]
      | "def" => ["all","hints","safety","value"]
      | "theorem" => ["all","value"]
      | "opaque" => ["all","isUnsafe","value"]
      | "inductive" => ["all","ctors","isRec","isReflexive","isUnsafe","numIndices","numNested","numParams"]
      | "constructor" => ["cidx","induct","isUnsafe","numFields","numParams"]
      | "recursor" => ["all","isUnsafe","k","numIndices","numMinors","numMotives","numParams","rules"]
      | "quotient" => ["kind"]
      | _ => []
    require (!requiredFields.isEmpty) "unknown body kind"
    exactKeys fields requiredFields
    for key in ["isUnsafe","isRec","isReflexive","k"] do
      if requiredFields.contains key then
        let v ← field fields key
        require (v == Json.bool true || v == Json.bool false) s!"{key} must be bool"
    for key in ["cidx","numFields","numParams","numIndices","numNested","numMotives","numMinors"] do
      if requiredFields.contains key then let _ ← natJson (← field fields key)
    for key in ["all","ctors"] do
      if requiredFields.contains key then
        for n in (← arr (← field fields key)) do validName n
    if kind == "constructor" then validName (← field fields "induct")
    if kind == "def" then
      let hints ← arr (← field fields "hints")
      require (!hints.isEmpty) "empty reducibility hints"
      let hint ← str hints[0]!
      if hint == "regular" then
        arity hints 2 hint
        let _ ← natJson hints[1]!
      else if ["opaque","abbrev"].contains hint then arity hints 1 hint
      else reject "unknown reducibility hint"
      require (["safe","unsafe","partial"].contains (← str (← field fields "safety"))) "unknown safety"
    if kind == "quotient" then
      require (["type","ctor","lift","ind"].contains (← str (← field fields "kind"))) "unknown quotient subtype"
    if ["def","theorem","opaque"].contains kind then
      validateExpr (← field fields "value") universes
    if kind == "recursor" then
      for rule in (← arr (← field fields "rules")) do
        exactKeys rule ["ctor","nfields","rhs"]
        validName (← field rule "ctor")
        let _ ← natJson (← field rule "nfields")
        validateExpr (← field rule "rhs") universes
    let b ← tagged "body" body
    require ((← str bodyId) == b) "body ID mismatch"
    let d ← tagged "declaration" (Json.mkObj [("statementId", Json.str statementId),("bodyId", Json.str b)])
    require ((← str declId) == d) "declaration ID mismatch"
  let vis ← field record "visibility"
  exactKeys vis ["run","moduleProvider","moduleSystem","loadedParts","bodyAvailable","axiomClassification","structuralExtras"]
  require (["restricted","recorded"].contains (← str (← field vis "run"))) "unexpected producing run"
  validName (← field vis "moduleProvider")
  let moduleSystem ← field vis "moduleSystem"
  require (moduleSystem == Json.bool true || moduleSystem == Json.bool false) "moduleSystem bool"
  let loadedParts ← arr (← field vis "loadedParts")
  let oleanPrefix := if moduleSystem == Json.bool true then
    [Json.str "olean",Json.str "olean.server",Json.str "olean.private"] else [Json.str "olean"]
  require (loadedParts.toList == oleanPrefix) "loaded olean parts mismatch"
  let extras ← arr (← field vis "structuralExtras")
  for n in extras do validName n
  require (nameSet extras == (extras.toList.map canonical)) "structuralExtras not sorted unique"
  let axClass ← str (← field vis "axiomClassification")
  require (["genuine","stub","unknown","not_axiom"].contains axClass) "unknown axiom classification"
  let bodyAvailable ← field vis "bodyAvailable"
  require (bodyAvailable == Json.bool (!body.isNull)) "body availability contradicts record"
  let kind ← if body.isNull then pure "unknown" else str (← field body "kind")
  if body.isNull then
    require (["stub", "unknown"].contains axClass) "bodyless classification unsupported"
  else
    require ((kind == "axiom") == (axClass == "genuine")) "axiom classification inconsistent with complete body"
  let edges ← field record "edges"
  exactKeys edges ["type","body","structural"]
  let statementType ← field statement "type"
  let (typeRefs, _) ← exprRefs statementType
  let edgeType ← arr (← field edges "type")
  require (nameSet typeRefs == nameSet edgeType) "type edge walker disagreement"
  if !body.isNull then
    let kind ← str (← field body "kind")
    let bodyFields ← field body "fields"
    let bodyValue := if ["def","theorem","opaque"].contains kind then bodyFields.getObjValD "value" else Json.null
    let (bodyRefs, _) ← bodyExprRefs bodyValue
    let edgeBody ← arr (← field edges "body")
    require (nameSet bodyRefs == nameSet edgeBody) "body edge walker disagreement"
  let intrinsic ← intrinsicStructural record
  let extras ← arr (← field vis "structuralExtras")
  let edgeStructural ← arr (← field edges "structural")
  require (nameSet (intrinsic ++ extras) == nameSet edgeStructural) s!"structural edge walker disagreement {canonical name}: derived={nameSet (intrinsic ++ extras)}, declared={nameSet edgeStructural}"
  for k in ["type","body","structural"] do
    let es ← arr (← field edges k)
    for n in es do validName n
    let texts := es.toList.map canonical
    require (texts == texts.mergeSort (· ≤ ·) && texts.eraseDups == texts) "edge set not sorted unique"


def frontierEntry (source : Json) (kind : String) (to : Json) (reason : String) (depth : Nat) : Json :=
  Json.mkObj [("from",source),("kind",Json.str kind),("to",to),
    ("reason",Json.str reason),("depth",Json.str (toString depth))]

def selectedKinds (dimension kind : String) : List String :=
  if dimension == "meaning" then
    if ["theorem","opaque","axiom"].contains kind then ["type","structural"]
    else ["type","structural","body"]
  else if dimension == "execution" then ["structural","body"]
  else ["type","structural","body"]

def recordKind (rec : Json) : String :=
  let body := rec.getObjValD "body"
  if body.isNull then "unknown" else
    match body.getObjVal? "kind" with | .ok (.str s) => s | _ => "unknown"

def graphReachability (dimension : String) (roots : Array Json) (admitted : Array Json)
    (recordPairs : Array (Json × String)) (executionExt : Json) (boundaries : Array Json)
    (nodeLimit edgeLimit depthLimit : Nat) : IO (Array Json × Nat × Array String × Array Json) := do
  let recordMap : Std.TreeMap.Raw String Json compare :=
    Std.TreeMap.Raw.ofList (recordPairs.toList.map (fun (r, _) => (canonical (r.getObjValD "name"), r)))
  let mut inputs : Array (Json × String × Json) := roots.map (fun n => (n, "root", n))
  let mut seen : Array String := #[]
  let mut cuts : Array Json := #[]
  if dimension == "execution" && !executionExt.isNull then
    let unsupported ← arr (← field executionExt "unsupportedKinds")
    let callback ← field executionExt "callbackTargets"
    let foreign ← field executionExt "foreignCorrespondence"
    if !unsupported.isEmpty || callback == Json.str "unknown" || foreign == Json.str "unknown" then
      for root in roots do
        cuts := cuts.push (frontierEntry root "execution" Json.null "executionUncertainty" 0)
  let mut usedBoundaries : Array Json := #[]
  let mut edgeCount := 0
  let mut depth := 0
  let mut sticky : Option String := none
  repeat
    if inputs.isEmpty then break
    let uniqueNames := (inputs.toList.map (fun (_,_,to) => to)).eraseDups
    let names := (uniqueNames.mergeSort (fun a b => canonical a ≤ canonical b)).toArray
    let mut atLevel : Array Json := #[]
    for name in names do
      let key := canonical name
      if !seen.contains key then
        let incoming := inputs.filter (fun (_,_,to) => to == name)
        let reason := match sticky with
          | some reason => reason
          | none =>
            if seen.size >= nodeLimit then "node_limit"
            else if depth > depthLimit then "depth_limit"
            else if (recordMap.get? key).isNone then "missing_record"
            else ""
        if reason != "" then
          if reason == "node_limit" || reason == "depth_limit" then sticky := some reason
          for (source,kind,to) in incoming do
            cuts := cuts.push (frontierEntry source kind to reason (if depth == 0 then 0 else depth-1))
        else
          unless admitted.toList.any (fun p => (p.getArrVal? 0).toOption == some name) do
            reject "available record omitted despite admission budget"
          seen := seen.push key
          atLevel := atLevel.push name
          if let some b := boundaries.toList.find? (fun b => (b.getObjValD "name") == name) then
            if !usedBoundaries.contains b then usedBoundaries := usedBoundaries.push b
          if ["axioms","proofAudit"].contains dimension &&
              !boundaries.toList.any (fun b => (b.getObjValD "name") == name) then
            if let some rec := recordMap.get? key then
              let classification := (rec.getObjValD "visibility").getObjValD "axiomClassification"
              if classification == Json.str "stub" || classification == Json.str "unknown" then
                for (source,kind,to) in incoming do
                  cuts := cuts.push (frontierEntry source kind to "axiom_classification_unknown" (if depth == 0 then 0 else depth-1))
    let mut next : Array (Json × String × Json) := #[]
    for name in atLevel do
      if boundaries.toList.any (fun b => (b.getObjValD "name") == name) then continue
      let some rec := recordMap.get? (canonical name) |
        reject "admitted record absent"
      let edges ← field rec "edges"
      let kinds := selectedKinds dimension (recordKind rec)
      if (← field rec "body").isNull && kinds.contains "body" then
        cuts := cuts.push (frontierEntry name "body" Json.null "bodyUnavailable" depth)
      let mut outEdges : Array (String × Json) := #[]
      for kind in kinds do
        for target in (← arr (← field edges kind)) do
          outEdges := outEdges.push (kind, target)
      if dimension == "execution" then
        if executionExt.isNull then
          cuts := cuts.push (frontierEntry name "execution" Json.null "executionExtensionUnavailable" depth)
        else
          let executionRecords ← arr (← field executionExt "records")
          let metadata := executionRecords.toList.find? (fun x => (x.getObjValD "name") == name)
          match metadata with
          | none => cuts := cuts.push (frontierEntry name "execution" Json.null "executionMetadataMissing" depth)
          | some m =>
            let replacement ← field m "replacement"
            if !replacement.isNull then outEdges := outEdges.push ("replacement", replacement)
            let coverage ← field executionExt "coverage"
            if coverage == Json.str "unknown" then
              cuts := cuts.push (frontierEntry name "execution" Json.null "executionCoverageUnknown" depth)
      for (kind,target) in outEdges do
        match sticky with
        | some reason => cuts := cuts.push (frontierEntry name kind target reason depth)
        | none =>
          if edgeCount >= edgeLimit then
            sticky := some "edge_limit"
            cuts := cuts.push (frontierEntry name kind target "edge_limit" depth)
          else
            edgeCount := edgeCount + 1
            next := next.push (name, kind, target)
    inputs := next
    depth := depth + 1
  return (cuts, edgeCount, seen, usedBoundaries)

def verifyDimension (j : Json) (path : String) (recordPairs : Array (Json × String))
    (executionExt : Json) (nodeLimit edgeLimit depthLimit : Nat) : IO Unit := do
  exactKeys j ["schema","dimension","roots","records","frontier","boundaries","axioms","foreign","status","closureId","visitedNodes","traversedEdges"]
  require ((← str (← field j "schema")) == "lakeport.context.dimension.v1") "unknown dimension schema"
  let dimension ← str (← field j "dimension")
  require (path == "dimensions/" ++ dimension ++ ".json") "dimension path mismatch"
  require (["meaning","axioms","proofAudit","execution"].contains dimension) "unknown dimension"
  let roots ← arr (← field j "roots")
  let recordMap : Std.TreeMap.Raw String (Json × String) compare :=
    Std.TreeMap.Raw.ofList (recordPairs.toList.map (fun (r, rid) => (canonical (r.getObjValD "name"), (r, rid))))
  let admitted ← arr (← field j "records")
  let frontier ← arr (← field j "frontier")
  let boundaries ← arr (← field j "boundaries")
  let _ ← decNat (← str (← field j "visitedNodes"))
  let _ ← decNat (← str (← field j "traversedEdges"))
  let closurePayload := Json.mkObj [
    ("ruleVersion", Json.str "lakeport.context.graph.v1"),
    ("dimension", Json.str dimension), ("roots", Json.arr roots),
    ("records", Json.arr admitted), ("frontier", Json.arr frontier),
    ("boundaries", Json.arr boundaries)]
  require ((← str (← field j "closureId")) == (← tagged "closure" closurePayload)) "closure ID mismatch"
  let sortedUnique := fun (xs : Array Json) =>
    let canon := xs.toList.map canonical
    canon == canon.mergeSort (· ≤ ·) && canon.eraseDups == canon
  require (sortedUnique roots && sortedUnique admitted && sortedUnique frontier && sortedUnique boundaries) "dimension sets not sorted unique"
  let mut names : Array String := #[]
  for pair in admitted do
    let fields ← arr pair
    require (fields.size == 2) "malformed admitted record"
    let name := fields[0]!
    let rid ← str fields[1]!
    require (hex64 rid) "malformed admitted record ID"
    let some (_, actual) := recordMap.get? (canonical name) |
      reject "admitted record missing"
    require (rid == actual) "admitted record ID mismatch"
    names := names.push (canonical name)
  require (names.toList.eraseDups == names.toList) "duplicate admitted Name"
  for root in roots do
    let present := names.contains (canonical root)
    let cut := frontier.toList.any (fun f => (f.getObjValD "from") == root || (f.getObjValD "to") == root)
    require (present || cut) "root neither admitted nor in frontier"
  let mut frontierKeys : Array (String × String × String) := #[]
  for f in frontier do
    exactKeys f ["from","kind","to","reason","depth"]
    let source := canonical (← field f "from")
    let kind ← str (← field f "kind")
    let to := canonical (← field f "to")
    let _ ← decNat (← str (← field f "depth"))
    frontierKeys := frontierKeys.push (source, kind, to)
  for pair in admitted do
    let fields ← arr pair
    let name := fields[0]!
    if boundaries.toList.any (fun b => (b.getObjValD "name") == name) then continue
    let some (rec, _) := recordMap.get? (canonical name) |
      reject "record disappeared"
    let edges ← field rec "edges"
    let body ← field rec "body"
    let kind := if body.isNull then "unknown" else
      match (body.getObjVal? "kind") with | .ok (.str s) => s | _ => "unknown"
    let kinds := selectedKinds dimension kind
    for edgeKind in kinds do
      for target in (← arr (← field edges edgeKind)) do
        let t := canonical target
        if !names.contains t then
          let key := (canonical name, edgeKind, t)
          let pinned := (boundaries.toList.any fun b => (b.getObjValD "name") == target)
          require (frontierKeys.contains key || pinned) s!"undeclared outgoing edge {dimension} {canonical name} {edgeKind} {t}"
  let (derivedCuts, followedEdges, reached, usedBoundaries) ← graphReachability dimension roots admitted recordPairs executionExt boundaries nodeLimit edgeLimit depthLimit
  require (nameSet usedBoundaries == nameSet boundaries) "pinned boundaries differ from traversal"
  let derived := (derivedCuts.toList.map canonical).mergeSort (· ≤ ·)
  let reported := (frontier.toList.map canonical).mergeSort (· ≤ ·)
  if derived != reported then
    let extra := derived.find? (fun x => !reported.contains x)
    let missing := reported.find? (fun x => !derived.contains x)
    reject s!"frontier differs from independent traversal {dimension}: derivedCount={derived.length}, reportedCount={reported.length}, firstExtra={extra}, firstMissing={missing}"
  let reportedEdges ← decNat (← str (← field j "traversedEdges"))
  require (followedEdges == reportedEdges) s!"traversed edge count mismatch {dimension}: derived={followedEdges}, reported={reportedEdges}"
  require (admitted.size == reached.size) "admitted records not exactly reachable"
  require (admitted.size == (← decNat (← str (← field j "visitedNodes")))) "visited node count mismatch"
  let status ← str (← field j "status")
  let axiomField ← field j "axioms"
  if ["axioms","proofAudit"].contains dimension && status == "complete" then
    let reportedAxioms ← arr axiomField
    let genuine := admitted.toList.filterMap (fun pair =>
      let name := (pair.getArrVal? 0).toOption.getD Json.null
      let recOpt := recordPairs.toList.find? (fun (r, _) => (r.getObjValD "name") == name)
      match recOpt with
      | some (rec, _) =>
        if (rec.getObjValD "visibility" |>.getObjValD "axiomClassification") == Json.str "genuine" then some name else none
      | none => none)
    require (nameSet genuine.toArray == nameSet reportedAxioms) "axiom set disagrees with genuine admitted records"
  else require axiomField.isNull "axiom set must be unknown outside complete axiom closure"
  let foreignField ← field j "foreign"
  if dimension != "execution" then require foreignField.isNull "foreign inventory outside execution"
  let rootMissing := frontier.toList.any (fun f =>
    (f.getObjValD "kind") == Json.str "root" &&
    (f.getObjValD "reason") == Json.str "missing_record")
  let rootBudget := frontier.toList.any (fun f =>
    (f.getObjValD "kind") == Json.str "root" &&
    (f.getObjValD "reason") == Json.str "node_limit")
  if rootMissing then require (status == "retrievalMissing") "missing root status mismatch"
  else if rootBudget then require (status == "boundedFailure") "blocked root status mismatch"
  else if frontier.isEmpty then
    if boundaries.isEmpty then require (status == "complete") "forged dimension status"
    else require (status == "completeModuloPinnedBoundary") "forged pinned status"
  else
    require (["incomplete","retrievalMissing","boundedFailure"].contains status) "forged complete status"

partial def stringRefs (j : Json) : Array String := Id.run do
  match j with
  | .arr a =>
    if a.size == 3 then
      match a[0]!, a[1]!, a[2]! with
      | .str h, .str start, .str stop =>
        if hex64 h && start.toNat?.isSome && stop.toNat?.isSome then return #[h]
      | _, _, _ => pure ()
    let mut refs : Array String := #[]
    for x in a do refs := refs ++ stringRefs x
    return refs
  | .obj o =>
    let mut refs : Array String := #[]
    for (_, v) in o.toList do refs := refs ++ stringRefs v
    return refs
  | _ => return #[]

def verifyReverseStructural (pairs : Array (Json × String)) : IO Unit := do
  let names := pairs.toList.map (fun (r,_) => canonical (r.getObjValD "name"))
  require (names.eraseDups == names) "duplicate record Name"
  for (induct, _) in pairs do
    if recordKind induct == "inductive" then
      let inductName ← field induct "name"
      let inductVis ← field induct "visibility"
      let inductProvider ← field inductVis "moduleProvider"
      let extras ← arr (← field inductVis "structuralExtras")
      for (rec, _) in pairs do
        if recordKind rec == "recursor" then
          let recBody ← field rec "body"
          let recFields ← field recBody "fields"
          let all ← arr (← field recFields "all")
          let recProvider ← field (← field rec "visibility") "moduleProvider"
          let shouldLink := all.contains inductName && recProvider == inductProvider
          let linked := extras.contains (← field rec "name")
          require (shouldLink == linked) "reverse structural index disagrees with present recursor"
      for extra in extras do
        if let some (rec, _) := pairs.toList.find? (fun (r, _) => (r.getObjValD "name") == extra) then
          require (recordKind rec == "recursor") "reverse structural extra is not recursor"

def backendName (s : String) : Json :=
  Json.arr #[Json.str "str", Json.arr #[Json.str "anonymous"], Json.str s]

def verifyExecution (j : Json) (backend : String) : IO Unit := do
  exactKeys j ["schema","coverage","unsupportedKinds","callbackTargets","foreignCorrespondence","sourceBinding","freshness","kernelReplay","logicalDependsOnExecution","sorry","records"]
  require ((← str (← field j "schema")) == "lakeport.context.execution.v1") "unknown execution schema"
  let coverage ← str (← field j "coverage")
  require (["unknown","recorded"].contains coverage) "unsupported execution coverage"
  require ((← field j "unsupportedKinds") == Json.arr #[Json.str "sourcePartial", Json.str "csimp",
    Json.str "init", Json.str "export", Json.str "noncomputable", Json.str "inline",
    Json.str "specialize", Json.str "builtins"]) "unsupported execution kinds claim"
  for key in ["callbackTargets","foreignCorrespondence","sourceBinding","freshness",
      "logicalDependsOnExecution","sorry"] do
    require ((← field j key) == Json.str "unknown") s!"unsupported execution claim: {key}"
  require ((← field j "kernelReplay") == Json.str "notPerformed") "unsupported kernel replay claim"
  let records ← arr (← field j "records")
  if coverage == "unknown" then require records.isEmpty "unknown execution coverage has records"
  let mut names : Array String := #[]
  for rec in records do
    exactKeys rec ["name","replacement","externVariants","selectedExtern","producingRun","coveredKinds"]
    let name ← field rec "name"
    validName name
    names := names.push (canonical name)
    let replacement ← field rec "replacement"
    if !replacement.isNull then validName replacement
    require ((← field rec "producingRun") == Json.str "recorded") "execution producing run"
    require ((← field rec "coveredKinds") == Json.arr #[Json.str "implementedBy", Json.str "extern"])
      "unsupported execution covered kinds"
    let variants ← field rec "externVariants"
    let selected ← field rec "selectedExtern"
    if variants.isNull then
      require selected.isNull "selected extern with unavailable variants"
    else
      let xs ← arr variants
      let mut expected := Json.null
      for x in xs do
        let parts ← arr x
        require (!parts.isEmpty) "empty extern variant"
        let tag ← str parts[0]!
        if tag == "opaque" then
          arity parts 1 "opaque extern variant"
          if expected.isNull then expected := x
        else
          require (["adhoc","inline","standard"].contains tag) "unknown extern variant"
          arity parts (if tag == "adhoc" then 2 else 3) "extern variant"
          validName parts[1]!
          if tag != "adhoc" then let _ ← str parts[2]!
          if expected.isNull && (parts[1]! == backendName "all" || parts[1]! == backendName backend) then
            expected := x
      require (selected == expected) "selected extern differs from first backend match"
  require (names.toList == names.toList.mergeSort (· ≤ ·) && names.toList.eraseDups == names.toList)
    "execution record Names not sorted unique"

def verifyRequestWire (request : Json) : IO Unit := do
  require (["c","llvm"].contains (← str (← field request "backend"))) "unsupported backend"
  require (["restricted","recorded"].contains (← str (← field request "metadataMode"))) "unknown metadata mode"
  let modules ← arr (← field request "modules")
  for n in modules do validName n
  let moduleTexts := modules.toList.map canonical
  require (moduleTexts.eraseDups == moduleTexts) "duplicate root module"
  for n in (← arr (← field request "roots")) do validName n
  let artifacts ← arr (← field request "artifacts")
  let artifactNames := artifacts.toList.map (fun e => canonical (e.getObjValD "module"))
  require (artifactNames.eraseDups == artifactNames) "duplicate artifact module"
  for entry in artifacts do
    exactKeys entry ["module","moduleSystem","parts"]
    validName (← field entry "module")
    let flag ← field entry "moduleSystem"
    require (flag == Json.bool true || flag == Json.bool false) "artifact moduleSystem bool"
    let parts ← arr (← field entry "parts")
    for part in parts do
      exactKeys part ["kind","path","sha256"]
      require (["olean","olean.server","olean.private","ir.sig","ir"].contains (← str (← field part "kind"))) "unknown artifact part"
      let _ ← str (← field part "path")
      require (hex64 (← str (← field part "sha256"))) "artifact hash malformed"
    let kinds := parts.toList.map (fun p => (p.getObjValD "kind"))
    let base := if flag == Json.bool false then [Json.str "olean"] else
      [Json.str "olean",Json.str "olean.server",Json.str "olean.private"]
    require (kinds == base || kinds == base ++ [Json.str "ir.sig",Json.str "ir"]) "artifact parts not exact ordered set"

def validNameArray (j : Json) : IO Unit := do
  let names ← arr j
  for name in names do validName name
  let texts := names.toList.map canonical
  require (texts == texts.mergeSort (· ≤ ·) && texts.eraseDups == texts) "Name array not sorted unique"

def validAxiomPairs (j : Json) : IO Unit := do
  let pairs ← arr j
  let mut roots : Array String := #[]
  for pair in pairs do
    let fields ← arr pair
    arity fields 2 "axiom pair"
    validName fields[0]!
    roots := roots.push (canonical fields[0]!)
    if !fields[1]!.isNull then validNameArray fields[1]!
  require (roots.toList.eraseDups == roots.toList) "duplicate axiom pair root"

def pairForRoot (j : Json) (root : Json) : Json :=
  ((arrayOrEmpty j).toList.find? (fun p => (p.getArrVal? 0).toOption == some root)).map
    (fun p => (p.getArrVal? 1).toOption.getD Json.null) |>.getD Json.null

def verifyRuns (manifest request : Json) (recordPairs : Array (Json × String)) : IO Unit := do
  let env ← field (← field manifest "exporter") "environmentIdentity"
  let tools ← field env "toolBinaries"
  exactKeys tools ["lean","lake","leanShared","export","import","kill"]
  for k in ["lean","lake","leanShared","export","import","kill"] do
    require (hex64 (← str (← field tools k))) s!"tool hash malformed: {k}"
  let recordIdMap : Std.TreeMap.Raw String String compare :=
    Std.TreeMap.Raw.ofList (recordPairs.toList.map (fun (r, rid) => (canonical (r.getObjValD "name"), rid)))
  let runs ← arr (← field manifest "runs")
  let mode ← str (← field request "metadataMode")
  require (runs.size == (if mode == "recorded" then 2 else 1)) "run count/mode mismatch"
  for i in [:runs.size] do
    let run := runs[i]!
    exactKeys run ["schema","mode","moduleOrder","recordIds","recordedAxioms","ownCollectorAxioms","axiomComparison","duplicateProviders","missingRoots","ambiguousNames","structuralProviderMismatch","observedFiles","inventoryCoverage","loadExts","initializerEnable","trustLevel","plugins","dynamicLibraries","sourceBinding"]
    require ((← str (← field run "schema")) == "lakeport.context.import-run.v1") "unknown run schema"
    require ((← str (← field run "mode")) == (if i == 0 then "restricted" else "recorded")) "run order mismatch"
    let artifacts ← arr (← field request "artifacts")
    let artifactOrder := artifacts.map (fun a => a.getObjValD "module")
    require ((← field run "moduleOrder") == Json.arr artifactOrder) "run module order differs from request"
    require ((← str (← field run "inventoryCoverage")) == "unknown") "unsupported inventory coverage claim"
    require ((← str (← field run "sourceBinding")) == "unknown") "unsupported source binding claim"
    require ((← field run "observedFiles").isNull) "unsupported observed-files claim"
    let recorded := i == 1
    require ((← field run "loadExts") == Json.bool recorded) "run loadExts flag"
    require ((← field run "initializerEnable") == Json.bool recorded) "run initializer flag"
    require ((← field run "trustLevel") == Json.str "0") "run trust level"
    require ((← field run "plugins") == Json.arr #[]) "unsupported plugin inventory"
    for key in ["missingRoots","ambiguousNames","structuralProviderMismatch"] do
      validNameArray (← field run key)
    let forbidden := (arrayOrEmpty (run.getObjValD "ambiguousNames")).toList ++
      (arrayOrEmpty (run.getObjValD "structuralProviderMismatch")).toList
    for name in forbidden do
      require ((recordIdMap.get? (canonical name)).isNone) "present record has ambiguous provider"
    let dupes ← arr (← field run "duplicateProviders")
    let mut duplicateNames : Array String := #[]
    for duplicate in dupes do
      let pair ← arr duplicate
      arity pair 2 "duplicate provider pair"
      validName pair[0]!
      duplicateNames := duplicateNames.push (canonical pair[0]!)
      let providers ← arr pair[1]!
      require (providers.size >= 2) "duplicate provider occurrence count"
      for provider in providers do validName provider
    require (duplicateNames.toList == duplicateNames.toList.mergeSort (· ≤ ·) &&
      duplicateNames.toList.eraseDups == duplicateNames.toList) "duplicate provider rows not sorted unique"
    let recordedAxioms ← field run "recordedAxioms"
    if recorded then validAxiomPairs recordedAxioms
    else require recordedAxioms.isNull "restricted run recorded axioms"
    let own ← field run "ownCollectorAxioms"
    validAxiomPairs own
    if recorded then require ((← arr own).isEmpty) "recorded run own collector axioms"
    let comparisons ← field run "axiomComparison"
    if recorded then require comparisons.isNull "recorded run axiom comparison"
    else if !comparisons.isNull then
      let rows ← arr comparisons
      let mut comparisonRoots : Array String := #[]
      for row in rows do
        exactKeys row ["root","status","own","recorded"]
        let root ← field row "root"
        validName root
        comparisonRoots := comparisonRoots.push (canonical root)
        let ownSet ← field row "own"
        let recordedSet ← field row "recorded"
        if !ownSet.isNull then validNameArray ownSet
        if !recordedSet.isNull then validNameArray recordedSet
        require (ownSet == pairForRoot own root) "own axiom comparison differs from run"
        let status ← str (← field row "status")
        require (status == "equal" || status == "notCompared") "axiom comparison status"
        if status == "equal" then
          require (!ownSet.isNull && ownSet == recordedSet) "false equal axiom comparison"
        else require (ownSet.isNull || recordedSet.isNull) "false notCompared axiom comparison"
      require (comparisonRoots.toList.eraseDups == comparisonRoots.toList) "duplicate axiom comparison root"
    let libs ← field run "dynamicLibraries"
    if !libs.isNull then
      let entries ← arr libs
      require (entries.size == 1) "dynamic library inventory shape"
      let lib := entries[0]!
      exactKeys lib ["path","sha256"]
      let path ← str (← field lib "path")
      require (path.startsWith "/" && path.endsWith "/libleanshared.so") "dynamic library path"
      require ((← field lib "sha256") == (← field tools "leanShared")) "mapped Lean library hash mismatch"
    let ids ← arr (← field run "recordIds")
    let mut idKeys : Array String := #[]
    for pair in ids do
      let p ← arr pair
      arity p 2 "run record ID pair"
      validName p[0]!
      require (hex64 (← str p[1]!)) "run record ID malformed"
      idKeys := idKeys.push (canonical p[0]!)
      if i == 0 then
        if let some rid := recordIdMap.get? (canonical p[0]!) then
          require ((← str p[1]!) == rid) "restricted run record ID differs from bundle record"
    require (idKeys.toList == idKeys.toList.mergeSort (· ≤ ·) && idKeys.toList.eraseDups == idKeys.toList) "run record IDs not sorted unique"
  if runs.size == 2 then
    let own := runs[0]!.getObjValD "ownCollectorAxioms"
    let recorded := runs[1]!.getObjValD "recordedAxioms"
    let comparisons := runs[0]!.getObjValD "axiomComparison"
    require (!comparisons.isNull) "missing cross-run axiom comparison"
    let ownRoots := (arrayOrEmpty own).toList.map (fun p => canonical ((p.getArrVal? 0).toOption.getD Json.null))
    let recordedRoots := (arrayOrEmpty recorded).toList.map (fun p => canonical ((p.getArrVal? 0).toOption.getD Json.null))
    let comparisonRoots := (arrayOrEmpty comparisons).toList.map (fun p => canonical (p.getObjValD "root"))
    require (ownRoots == recordedRoots && ownRoots == comparisonRoots) "cross-run axiom root sets differ"
    for row in (← arr comparisons) do
      let root ← field row "root"
      require ((← field row "recorded") == pairForRoot recorded root) "recorded axiom comparison differs from run"

def verifyBundle (bundle : System.FilePath) (expect : String) : IO Unit := do
  require (hex64 expect) "expected environment ID must be lowercase SHA-256"
  require ((← bundle.symlinkMetadata).type == .dir) "bundle is not a real directory"
  let manifestPath := bundle / "manifest.json"
  require ((← manifestPath.symlinkMetadata).type == .file) "manifest is not a regular file"
  let manifest ← readCanonical manifestPath
  exactKeys manifest ["schema","envID","requestId","exporter","runs","files","roots","dimensions"]
  require ((← str (← field manifest "schema")) == "lakeport.context.bundle.v1") "unknown bundle schema"
  let envID ← str (← field manifest "envID")
  require (envID == expect) "stale or unexpected environment"
  let exporter ← field manifest "exporter"
  exactKeys exporter ["tool","schema","toolchain","environmentIdentity"]
  let calcEnv ← tagged "environment" (← field exporter "environmentIdentity")
  require (calcEnv == envID) "environment identity mismatch"
  let side := bundle.toString
  require (!(← System.FilePath.pathExists (side ++ ".failure.json"))) "latest attempt has failure sidecar"
  let start ← readCanonical (side ++ ".attempt-start.json")
  exactKeys start ["schema","attemptId","rawRequestHash","requestId","expectedEnv","status"]
  require ((← str (← field start "schema")) == "lakeport.context.attempt.v1") "attempt schema"
  require ((← str (← field start "status")) == "started") "attempt not started"
  let requestBytes ← IO.FS.readBinFile (side ++ ".request.json")
  let some requestText := String.fromUTF8? requestBytes | reject "request invalid UTF-8"
  let .ok request := Json.parse requestText | reject "request invalid JSON"
  require (noNumbers request) "request JSON numbers forbidden"
  let requestChars := requestText.toList.toArray
  require (skipSpace requestChars (← scanKeys requestChars 0) == requestChars.size) "request trailing input or malformed keys"
  let keys ← objectKeys request
  let required := ["schema","modules","artifacts","roots","dimensions","limits","backend","policyId","expectedEnv","metadataMode"]
  for k in required do require (keys.contains k) s!"missing request field {k}"
  for k in keys do require (required.contains k || ["edgeKinds","pinnedBoundaries"].contains k) s!"unknown request field {k}"
  require ((← str (← field request "schema")) == "lakeport.context.export.v1") "unknown request schema"
  verifyRequestWire request
  let envPayload ← field exporter "environmentIdentity"
  for k in ["modules","artifacts","backend","policyId"] do
    require ((← field envPayload k) == (← field request k)) s!"environment binding differs from request: {k}"
  require ((← field envPayload "importMode") == (← field request "metadataMode")) "environment import mode differs from request"
  let artifactsForOrder ← arr (← field request "artifacts")
  require ((← field envPayload "effectiveOrder") == Json.arr (artifactsForOrder.map (fun a => a.getObjValD "module")))
    "environment effective order differs from request artifacts"
  let requestId ← tagged "request" request
  require ((← str (← field manifest "requestId")) == requestId) "manifest request mismatch"
  require ((← str (← field start "requestId")) == requestId) "latest attempt request mismatch"
  let reqExpected ← field request "expectedEnv"
  if !reqExpected.isNull then require ((← str reqExpected) == envID) "request expectedEnv mismatch"
  let startExpected ← field start "expectedEnv"
  require (startExpected == reqExpected) "attempt expectedEnv mismatch"
  let requestRaw ← rawHash (side ++ ".request.json")
  require ((← str (← field start "rawRequestHash")) == requestRaw) "raw request hash mismatch"
  let receipt ← readCanonical (side ++ ".receipt.json")
  exactKeys receipt ["schema","attemptId","requestId","manifestSha256","envID","status"]
  require ((← str (← field receipt "schema")) == "lakeport.context.receipt.v1") "receipt schema"
  require ((← str (← field receipt "status")) == "complete") "receipt not complete"
  require ((← field receipt "attemptId") == (← field start "attemptId")) "old success after failed/latest attempt"
  require ((← str (← field receipt "requestId")) == requestId) "receipt request mismatch"
  require ((← str (← field receipt "envID")) == envID) "receipt environment mismatch"
  let manifestHash ← rawHash manifestPath
  require ((← str (← field receipt "manifestSha256")) == manifestHash) "receipt manifest hash mismatch"
  let files ← arr (← field manifest "files")
  let mut paths : Array String := #[]
  let mut recordPairs : Array (Json × String) := #[]
  let mut dimensions : Array (String × Json) := #[]
  let mut execution : Option Json := none
  for entry in files do
    exactKeys entry ["path","sha256","bytes"]
    let rel ← str (← field entry "path")
    require (safeRel rel && expectedFilePath rel) s!"unsafe or unknown bundle path: {rel}"
    paths := paths.push rel
    let p := bundle / rel
    require ((← (bundle / ((rel.splitOn "/").head!)).symlinkMetadata).type == .dir) "symlink bundle directory"
    require ((← p.symlinkMetadata).type == .file) "symlink or special bundle file"
    let bytes ← IO.FS.readBinFile p
    require (bytes.size == (← decNat (← str (← field entry "bytes")))) s!"byte count mismatch: {rel}"
    let h ← rawHash p
    require ((← str (← field entry "sha256")) == h) s!"file hash mismatch: {rel}"
    if rel.endsWith ".json" then
      let j ← readCanonical p
      if rel.startsWith "records/" then
        pairNameId j rel
        recordPairs := recordPairs.push (j, ← tagged "record" j)
      else if rel.startsWith "dimensions/" then dimensions := dimensions.push (rel, j)
      else if rel == "ext/execution.v1.json" then execution := some j
  let pl := paths.toList
  require (pl == pl.mergeSort (· ≤ ·) && pl.eraseDups == pl) "duplicate or unsorted manifest paths"
  let referencedStrings := (recordPairs.toList.flatMap (fun (r,_) => (stringRefs r).toList)).eraseDups.mergeSort (· ≤ ·)
  let actualStrings := (pl.filter (fun p => p.startsWith "strings/")).map (fun p => (p.drop 8).toString)
  require (referencedStrings == actualStrings) "string table differs from record references"
  require ((← bundle.symlinkMetadata).type == .dir) "bundle directory is not a real directory"
  let mut seen : Array String := #[]
  for dirEntry in (← bundle.readDir) do
    let top := dirEntry.fileName
    let typ := (← dirEntry.path.symlinkMetadata).type
    if top == "manifest.json" then
      require (typ == .file) "manifest is not regular file"
    else
      require (["records","strings","dimensions","ext"].contains top && typ == .dir) "extra file or symlink in bundle"
      for entry in (← dirEntry.path.readDir) do
        require ((← entry.path.symlinkMetadata).type == .file) "nested directory or symlink in bundle"
        seen := seen.push (top ++ "/" ++ entry.fileName)
  require (seen.toList.mergeSort (· ≤ ·) == pl) "manifest file set differs from directory"
  verifyReverseStructural recordPairs
  verifyRuns manifest request recordPairs
  if let some ext := execution then verifyExecution ext (← str (← field request "backend"))
  let executionExt := execution.getD Json.null
  let reqRoots ← arr (← field request "roots")
  require ((← field manifest "roots") == Json.arr reqRoots) "manifest roots differ from request"
  let reqDims ← arr (← field request "dimensions")
  require ((← field manifest "dimensions") == Json.arr reqDims) "manifest dimensions differ from request"
  let labels := reqDims.toList.map canonical
  let fixed := (["meaning","axioms","proofAudit","execution"] : List String).filter (fun d => labels.contains (canonical (Json.str d)))
  require (labels == fixed.map (fun d => canonical (Json.str d))) "dimensions not in fixed order"
  require (dimensions.size == reqDims.size) "dimension file count mismatch"
  let rootTexts := reqRoots.toList.map canonical
  let sortedRoots := rootTexts.mergeSort (· ≤ ·)
  require (rootTexts.eraseDups == rootTexts) "duplicate request root"
  let limits ← field request "limits"
  exactKeys limits ["nodes","edges","depth","inputBytes","outputBytes","wallMilliseconds"]
  let nodeLimit ← decNat (← str (← field limits "nodes"))
  let edgeLimit ← decNat (← str (← field limits "edges"))
  let depthLimit ← decNat (← str (← field limits "depth"))
  for k in ["inputBytes","outputBytes","wallMilliseconds"] do
    let _ ← decNat (← str (← field limits k))
  let outputLimit ← decNat (← str (← field limits "outputBytes"))
  let mut outputSize := (← IO.FS.readBinFile manifestPath).size
  for entry in files do
    outputSize := outputSize + (← decNat (← str (← field entry "bytes")))
  require (outputSize <= outputLimit) "published bundle exceeds whole-output limit"
  let requestKeys ← objectKeys request
  if requestKeys.contains "edgeKinds" then
    let kinds ← arr (← field request "edgeKinds")
    let kindTexts := kinds.toList.map canonical
    require (kindTexts == kindTexts.mergeSort (· ≤ ·) && kindTexts.eraseDups == kindTexts) "edgeKinds not sorted unique"
    for k in kinds do
      require (["type","body","structural","replacement","foreign"].contains (← str k)) "unknown edge kind"
    let selected := kinds.toList.map (fun x => (x.getStr?).toOption.getD "")
    let need := if labels.contains (canonical (Json.str "execution")) then
      ["body","structural","replacement"] else []
    let need := if labels.any (fun x => x != canonical (Json.str "execution")) then
      ["type","body","structural"] ++ need else need
    for k in need do require (selected.contains k) s!"selected edge kinds omit required {k}"
  if requestKeys.contains "pinnedBoundaries" then
    for pin in (← arr (← field request "pinnedBoundaries")) do
      exactKeys pin ["name","artifactHash","statementId"]
      validName (← field pin "name")
      require (hex64 (← str (← field pin "artifactHash"))) "bad pin artifact hash"
      require (hex64 (← str (← field pin "statementId"))) "bad pin statement ID"
  let requestPins := if requestKeys.contains "pinnedBoundaries" then
    arrayOrEmpty (request.getObjValD "pinnedBoundaries") else #[]
  let pinNames := requestPins.toList.map (fun p => canonical (p.getObjValD "name"))
  require (pinNames.eraseDups == pinNames) "duplicate pinned boundary Name"
  for (rel, dimension) in dimensions do
    for boundary in (← arr (← field dimension "boundaries")) do
      require (requestPins.contains boundary) "unrequested pinned boundary"
      let pinName ← field boundary "name"
      let some (rec, _) := recordPairs.toList.find? (fun (r, _) => (r.getObjValD "name") == pinName) |
        reject "pinned boundary record absent"
      require ((← field rec "statementId") == (← field boundary "statementId")) "pin statement mismatch"
      let provider ← field (← field rec "visibility") "moduleProvider"
      let artifacts ← arr (← field request "artifacts")
      let some artifact := artifacts.toList.find? (fun a => (a.getObjValD "module") == provider) |
        reject "pin provider artifact absent"
      let parts ← arr (← field artifact "parts")
      let matched := parts.toList.any (fun p =>
        (p.getObjValD "sha256") == (boundary.getObjValD "artifactHash"))
      require matched "pin artifact hash mismatch"
    let dRoots ← arr (← field dimension "roots")
    require ((dRoots.toList.map canonical) == sortedRoots) "dimension roots differ from request"
    verifyDimension dimension rel recordPairs executionExt nodeLimit edgeLimit depthLimit
  let allComplete := dimensions.toList.all (fun (_,d) =>
    [Json.str "complete", Json.str "completeModuloPinnedBoundary"].contains (d.getObjValD "status"))
  if allComplete then
    for pin in requestPins do
      let used := dimensions.toList.any (fun (_,d) => (arrayOrEmpty (d.getObjValD "boundaries")).contains pin)
      require used "globally unused pinned boundary"
  let admittedUnion := ((dimensions.toList.flatMap fun (_,d) =>
    (arrayOrEmpty (d.getObjValD "records")).toList.map fun pair =>
      canonical ((pair.getArrVal? 0).toOption.getD Json.null)).eraseDups).mergeSort (· ≤ ·)
  let fileNames := ((recordPairs.toList.map fun (r,_) => canonical (r.getObjValD "name")).eraseDups).mergeSort (· ≤ ·)
  require (admittedUnion == fileNames) "record files differ from union of requested dimension records"
  let dimensionPaths := dimensions.toList.map Prod.fst
  let expectedDimensionPaths := (fixed.map (fun d => "dimensions/" ++ d ++ ".json")).mergeSort (· ≤ ·)
  require (dimensionPaths.mergeSort (· ≤ ·) == expectedDimensionPaths) "dimension files differ from selection"
  IO.println s!"integrity verified: {files.size} files, envID {envID}"

end ContextConsumer

open ContextConsumer

def main (args : List String) : IO UInt32 := do
  try
    match args with
    | ["verify", "--bundle", b, "--expect", e] =>
      verifyBundle b e
      return 0
    | _ =>
      IO.eprintln "usage: context-consumer verify --bundle B --expect ENV_ID"
      return 2
  catch e =>
    IO.eprintln s!"REJECT: {e}"
    return 1
