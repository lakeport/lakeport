import Lakeport.Context.Canon
import Lean.Expr
import Lean.Data.KVMap

namespace Lakeport.Context.Codec
open Lean

private def ja (xs : List Json) : Json := Json.arr xs.toArray
private def js (s : String) : Json := Json.str s
private def jn (n : Nat) : Json := js (toString n)
private def fail (s : String) : Except String α := .error s
private def arr (j : Json) (n : Nat) : Except String (Array Json) := do
  let a ← j.getArr?
  if a.size != n then fail s!"expected array of {n} fields" else pure a
private def field (a : Array Json) (i : Nat) : Except String Json :=
  match a[i]? with | some x => .ok x | none => .error s!"missing field {i}"
private def nat (j : Json) : Except String Nat := do
  Canon.natString (← j.getStr?)
private def int (j : Json) : Except String Int := do
  let s ← j.getStr?
  if s.startsWith "-" then
    let t := s.drop 1 |>.toString
    let n ← Canon.natString t
    if n == 0 then fail "negative zero" else pure (-(Int.ofNat n))
  else pure (Int.ofNat (← Canon.natString s))
private def tag (a : Array Json) : Except String String := do
  (← field a 0).getStr?
private def ix (a : Array α) (i : Nat) : Except String α := match a[i]? with | some x => .ok x | none => .error s!"invalid reference {i}"

partial def nameToJson : Name → Json
  | .anonymous => ja [js "anonymous"]
  | .str p s => ja [js "str", nameToJson p, js s]
  | .num p n => ja [js "num", nameToJson p, jn n]

partial def nameFromJson (j : Json) : Except String Name := do
  let a ← j.getArr?
  match ← tag a with
  | "anonymous" => let _ ← arr j 1; pure .anonymous
  | "str" => let _ ← arr j 3; pure (.str (← nameFromJson (← field a 1)) (← (← field a 2).getStr?))
  | "num" => let _ ← arr j 3; pure (.num (← nameFromJson (← field a 1)) (← nat (← field a 2)))
  | _ => fail "invalid Name tag"

private def binderToJson : BinderInfo → Json
  | .default => js "default"
  | .implicit => js "implicit"
  | .strictImplicit => js "strictImplicit"
  | .instImplicit => js "instImplicit"
private def binderFromJson (j : Json) : Except String BinderInfo := do
  match ← j.getStr? with
  | "default" => pure .default
  | "implicit" => pure .implicit
  | "strictImplicit" => pure .strictImplicit
  | "instImplicit" => pure .instImplicit
  | _ => fail "invalid binder"

private structure EncState where
  levels : Array Json := #[]
  nodes : Array Json := #[]
  strings : Array (String × String) := #[]
  exprCache : Array (Expr × Nat) := #[]

private abbrev EncM := StateT EncState (Except String)
private def internLevel (j : Json) : EncM Nat := do
  let s ← get
  for i in [:s.levels.size] do
    if s.levels[i]! == j then return i
  set {s with levels := s.levels.push j}
  return s.levels.size
private def internNode (j : Json) : EncM Nat := do
  let s ← get
  for i in [:s.nodes.size] do
    if s.nodes[i]! == j then return i
  set {s with nodes := s.nodes.push j}
  return s.nodes.size
private def raw (r : Substring.Raw) : EncM Json := do
  let h := Canon.sha256 r.str.toUTF8
  let s ← get
  if s.strings.any (fun x => x.1 == h && x.2 != r.str) then
    throw "raw string hash collision"
  if !(s.strings.any (fun x => x.1 == h)) then
    set {s with strings := s.strings.push (h, r.str)}
  return ja [js h, jn r.startPos.byteIdx, jn r.stopPos.byteIdx]
private def pos (p : String.Pos.Raw) : Json := jn p.byteIdx
private def info (i : SourceInfo) : EncM Json := do
  match i with
  | .none => pure (ja [js "none"])
  | .synthetic p q c => pure (ja [js "synthetic", pos p, pos q, .bool c])
  | .original l p t q => pure (ja [js "original", ← raw l, pos p, ← raw t, pos q])
private def pre (p : Syntax.Preresolved) : Json :=
  match p with
  | .namespace n => ja [js "namespace", nameToJson n]
  | .decl n fs => ja [js "decl", nameToJson n, .arr (fs.toArray.map js)]
private partial def encodeSyntax (s : Syntax) : EncM Json := do
  match s with
  | .missing => pure (ja [js "missing"])
  | .node i k xs =>
    let mut ys := #[]
    for x in xs do ys := ys.push (← encodeSyntax x)
    pure (ja [js "node", ← info i, nameToJson k, .arr ys])
  | .atom i s => pure (ja [js "atom", ← info i, js s])
  | .ident i r n ps => pure (ja [js "ident", ← info i, ← raw r, nameToJson n, .arr (ps.toArray.map pre)])
private def value (v : DataValue) : EncM Json := do
  match v with
  | .ofString s => pure (ja [js "string", js s])
  | .ofBool b => pure (ja [js "bool", .bool b])
  | .ofName n => pure (ja [js "name", nameToJson n])
  | .ofNat n => pure (ja [js "nat", jn n])
  | .ofInt i => pure (ja [js "int", js (toString i)])
  | .ofSyntax s => pure (ja [js "syntax", ← encodeSyntax s])
private def mdata (m : MData) : EncM Json := do
  let mut a := #[]
  for (n,v) in m.entries do a := a.push (ja [nameToJson n, ← value v])
  pure (.arr a)
private partial def level (l : Level) : EncM Nat := do
  let j ← match l with
    | .zero => pure (ja [js "zero"])
    | .succ u => pure (ja [js "succ", jn (← level u)])
    | .max u v => pure (ja [js "max", jn (← level u), jn (← level v)])
    | .imax u v => pure (ja [js "imax", jn (← level u), jn (← level v)])
    | .param n => pure (ja [js "param", nameToJson n])
    | .mvar _ => throw "level metavariable"
  internLevel j
private unsafe def expr (e : Expr) : EncM Nat := do
  let s ← get
  for (cached, index) in s.exprCache do
    if ptrEq cached e then return index
  let j ← match e with
    | .bvar n => pure (ja [js "bvar", jn n])
    | .sort u => pure (ja [js "sort", jn (← level u)])
    | .const n us =>
      let mut a := #[]
      for u in us do a := a.push (jn (← level u))
      pure (ja [js "const", nameToJson n, .arr a])
    | .app f a => pure (ja [js "app", jn (← expr f), jn (← expr a)])
    | .lam n t b bi => pure (ja [js "lam", nameToJson n, jn (← expr t), jn (← expr b), binderToJson bi])
    | .forallE n t b bi => pure (ja [js "forall", nameToJson n, jn (← expr t), jn (← expr b), binderToJson bi])
    | .letE n t v b nd => pure (ja [js "let", nameToJson n, jn (← expr t), jn (← expr v), jn (← expr b), .bool nd])
    | .lit (.natVal n) => pure (ja [js "nat", jn n])
    | .lit (.strVal s) => pure (ja [js "string", js s])
    | .mdata m e => pure (ja [js "mdata", ← mdata m, jn (← expr e)])
    | .proj n i e => pure (ja [js "proj", nameToJson n, jn i, jn (← expr e)])
    | .fvar _ => throw "free variable"
    | .mvar _ => throw "expression metavariable"
  let index ← internNode j
  modify fun s => {s with exprCache := s.exprCache.push (e, index)}
  return index

structure Encoded where
  json : Json
  strings : Array (String × String)

private unsafe def encodeExprUnchecked (e : Expr) : Except String Encoded := do
  let (r,s) ← (expr e).run {}
  pure ⟨Json.mkObj [("levels", .arr s.levels), ("nodes", .arr s.nodes), ("root", jn r)], s.strings⟩

private def pRaw (j : Json) (strings : Array (String × String)) : Except String Substring.Raw := do
  let a ← arr j 3
  let h ← (← field a 0).getStr?
  if h.length != 64 || !h.toList.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')) then fail "invalid string hash"
  let mut found : Option String := none
  for (k,v) in strings do
    if k == h then
      if found.isSome then fail "duplicate string entry"
      found := some v
  let s ← match found with | some x => pure x | none => fail "missing string entry"
  if Canon.sha256 s.toUTF8 != h then fail "string hash mismatch"
  pure ⟨s, ⟨← nat (← field a 1)⟩, ⟨← nat (← field a 2)⟩⟩
private def pPos (j : Json) : Except String String.Pos.Raw := do
  pure ⟨← nat j⟩
private def pInfo (j : Json) (ss : Array (String × String)) : Except String SourceInfo := do
  let a ← j.getArr?
  match ← tag a with
  | "none" => let _ ← arr j 1; pure .none
  | "synthetic" => let _ ← arr j 4; pure (.synthetic (← pPos (← field a 1)) (← pPos (← field a 2)) (← (← field a 3).getBool?))
  | "original" => let _ ← arr j 5; pure (.original (← pRaw (← field a 1) ss) (← pPos (← field a 2)) (← pRaw (← field a 3) ss) (← pPos (← field a 4)))
  | _ => fail "invalid source info"
private def pPre (j : Json) : Except String Syntax.Preresolved := do
  let a ← j.getArr?
  match ← tag a with
  | "namespace" => let _ ← arr j 2; pure (.namespace (← nameFromJson (← field a 1)))
  | "decl" =>
    let _ ← arr j 3
    let mut fs := []
    for x in (← (← field a 2).getArr?) do fs := fs ++ [← x.getStr?]
    pure (.decl (← nameFromJson (← field a 1)) fs)
  | _ => fail "invalid preresolved"
private partial def pSyntax (j : Json) (ss : Array (String × String)) : Except String Syntax := do
  let a ← j.getArr?
  match ← tag a with
  | "missing" => let _ ← arr j 1; pure .missing
  | "node" =>
    let _ ← arr j 4
    let mut xs := #[]
    for x in (← (← field a 3).getArr?) do xs := xs.push (← pSyntax x ss)
    pure (.node (← pInfo (← field a 1) ss) (← nameFromJson (← field a 2)) xs)
  | "atom" => let _ ← arr j 3; pure (.atom (← pInfo (← field a 1) ss) (← (← field a 2).getStr?))
  | "ident" =>
    let _ ← arr j 5
    let mut ps := []
    for x in (← (← field a 4).getArr?) do ps := ps ++ [← pPre x]
    pure (.ident (← pInfo (← field a 1) ss) (← pRaw (← field a 2) ss) (← nameFromJson (← field a 3)) ps)
  | _ => fail "invalid Syntax tag"
private def pValue (j : Json) (ss : Array (String × String)) : Except String DataValue := do
  let a ← arr j 2
  match ← tag a with
  | "string" => pure (.ofString (← (← field a 1).getStr?))
  | "bool" => pure (.ofBool (← (← field a 1).getBool?))
  | "name" => pure (.ofName (← nameFromJson (← field a 1)))
  | "nat" => pure (.ofNat (← nat (← field a 1)))
  | "int" => pure (.ofInt (← int (← field a 1)))
  | "syntax" => pure (.ofSyntax (← pSyntax (← field a 1) ss))
  | _ => fail "invalid DataValue tag"
private def pMData (j : Json) (ss : Array (String × String)) : Except String MData := do
  let mut es := []
  for x in (← j.getArr?) do
    let a ← arr x 2
    es := es ++ [(← nameFromJson (← field a 0), ← pValue (← field a 1) ss)]
  pure ⟨es⟩
private def ref (a : Array α) (j : Json) (bound : Nat) : Except String α := do
  let i ← nat j
  if i >= bound then fail "forward or cyclic reference"
  ix a i
private def pLevel (j : Json) (a : Array Level) (i : Nat) : Except String Level := do
  let xs ← j.getArr?
  match ← tag xs with
  | "zero" => let _ ← arr j 1; pure .zero
  | "succ" => let _ ← arr j 2; pure (.succ (← ref a (← field xs 1) i))
  | "max" => let _ ← arr j 3; pure (.max (← ref a (← field xs 1) i) (← ref a (← field xs 2) i))
  | "imax" => let _ ← arr j 3; pure (.imax (← ref a (← field xs 1) i) (← ref a (← field xs 2) i))
  | "param" => let _ ← arr j 2; pure (.param (← nameFromJson (← field xs 1)))
  | _ => fail "invalid Level tag"
private def pExpr (j : Json) (a : Array Expr) (ls : Array Level) (ss : Array (String × String)) (i : Nat) : Except String Expr := do
  let xs ← j.getArr?
  match ← tag xs with
  | "bvar" => let _ ← arr j 2; pure (.bvar (← nat (← field xs 1)))
  | "sort" => let _ ← arr j 2; pure (.sort (← ix ls (← nat (← field xs 1))))
  | "const" =>
    let _ ← arr j 3
    let mut us := []
    for x in (← (← field xs 2).getArr?) do us := us ++ [← ix ls (← nat x)]
    pure (.const (← nameFromJson (← field xs 1)) us)
  | "app" => let _ ← arr j 3; pure (.app (← ref a (← field xs 1) i) (← ref a (← field xs 2) i))
  | "lam" => let _ ← arr j 5; pure (.lam (← nameFromJson (← field xs 1)) (← ref a (← field xs 2) i) (← ref a (← field xs 3) i) (← binderFromJson (← field xs 4)))
  | "forall" => let _ ← arr j 5; pure (.forallE (← nameFromJson (← field xs 1)) (← ref a (← field xs 2) i) (← ref a (← field xs 3) i) (← binderFromJson (← field xs 4)))
  | "let" => let _ ← arr j 6; pure (.letE (← nameFromJson (← field xs 1)) (← ref a (← field xs 2) i) (← ref a (← field xs 3) i) (← ref a (← field xs 4) i) (← (← field xs 5).getBool?))
  | "nat" => let _ ← arr j 2; pure (.lit (.natVal (← nat (← field xs 1))))
  | "string" => let _ ← arr j 2; pure (.lit (.strVal (← (← field xs 1).getStr?)))
  | "mdata" => let _ ← arr j 3; pure (.mdata (← pMData (← field xs 1) ss) (← ref a (← field xs 2) i))
  | "proj" => let _ ← arr j 4; pure (.proj (← nameFromJson (← field xs 1)) (← nat (← field xs 2)) (← ref a (← field xs 3) i))
  | _ => fail "invalid Expr tag"
private unsafe def looseDepth (e : Expr) : StateM (Array (Expr × Nat)) Nat := do
  for (cached, depth) in (← get) do
    if ptrEq cached e then return depth
  let depth ← match e with
    | .bvar n => pure (n+1)
    | .app f a => pure (max (← looseDepth f) (← looseDepth a))
    | .lam _ t b _ | .forallE _ t b _ =>
      pure (max (← looseDepth t) ((← looseDepth b) - 1))
    | .letE _ t v b _ =>
      pure (max (max (← looseDepth t) (← looseDepth v)) ((← looseDepth b) - 1))
    | .mdata _ x | .proj _ _ x => looseDepth x
    | _ => pure 0
  modify (·.push (e,depth))
  return depth

private unsafe def checkScope (e : Expr) : Except String Unit := do
  if (Id.run ((looseDepth e).run' #[])) != 0 then throw "out-of-scope bvar"

unsafe def encodeExpr (e : Expr) : Except String Encoded := do
  checkScope e
  encodeExprUnchecked e

unsafe def decodeExpr (json : Json) (strings : Array (String × String)) (params : List Name) : Except String Expr := do
  let o ← json.getObj?
  if o.size != 3 then fail "invalid expression object fields"
  let lj ← json.getObjVal? "levels"
  let nj ← json.getObjVal? "nodes"
  let rj ← json.getObjVal? "root"
  let mut ls := #[]
  for j in (← lj.getArr?) do
    let l ← pLevel j ls ls.size
    match l with
    | .param n => if !params.contains n then fail "undeclared universe parameter"
    | _ => pure ()
    ls := ls.push l
  let mut es := #[]
  for j in (← nj.getArr?) do es := es.push (← pExpr j es ls strings es.size)
  let r ← nat rj
  if es.isEmpty || r != es.size - 1 then fail "root must be last node"
  let e ← ix es r
  checkScope e
  let re ← encodeExpr e
  if re.json != json then fail "noncanonical DAG"
  if re.strings.size != strings.size then fail "unused or duplicate strings"
  for (h,s) in strings do
    if !(re.strings.any (fun x => x.1 == h && x.2 == s)) then fail "noncanonical string table"
  pure e

/-- Select exactly the full source strings referenced by one expression from a
    bundle-wide table. The strict decoder then validates every raw field and hash. -/
private partial def rawHashes (j : Json) : Array String :=
  match j with
  | .arr a => Id.run do
    let mut out := #[]
    if a.size >= 2 then
      match a[0]! with
      | .str "original" =>
        if let .arr r := a[1]! then
          if let some (Json.str h) := r[0]? then out := out.push h
        if a.size >= 4 then
          if let .arr r := a[3]! then
            if let some (Json.str h) := r[0]? then out := out.push h
      | .str "ident" =>
        if a.size >= 3 then
          if let .arr r := a[2]! then
            if let some (Json.str h) := r[0]? then out := out.push h
      | _ => pure ()
    for x in a do out := out ++ rawHashes x
    return out
  | .obj o => o.foldl (init := #[]) (fun xs _ v => xs ++ rawHashes v)
  | _ => #[]

def referencedStrings (json : Json) (strings : Array (String × String)) : Except String (Array (String × String)) := do
  let mut out := #[]
  for h in rawHashes json do
    if out.any (fun x => x.1 == h) then continue
    let some entry := strings.find? (fun x => x.1 == h) | throw "missing referenced source string"
    out := out.push entry
  return out

unsafe def decodeExprFromBundle (json : Json) (strings : Array (String × String))
    (params : List Name) : Except String Expr := do
  decodeExpr json (← referencedStrings json strings) params

end Lakeport.Context.Codec
