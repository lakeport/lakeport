import Lakeport.Context.Codec

open Lean Lakeport.Context

private def check (ok : Bool) (msg : String) : IO Unit :=
  unless ok do throw <| IO.userError msg

private unsafe def roundtrip (e : Expr) (params : List Name := []) : IO Codec.Encoded := do
  let .ok enc := Codec.encodeExpr e | throw <| IO.userError "encode failed"
  let .ok dec := Codec.decodeExpr enc.json enc.strings params | throw <| IO.userError "decode failed"
  let .ok enc2 := Codec.encodeExpr dec | throw <| IO.userError "reencode failed"
  check (enc.json == enc2.json && enc.strings == enc2.strings) "roundtrip differs"
  pure enc

private def isErr : Except String α → Bool
  | .error _ => true
  | .ok _ => false

private unsafe def bad (j : Json) (ss : Array (String × String) := #[]) : IO Unit :=
  check (isErr (Codec.decodeExpr j ss [])) "malformed DAG accepted"

private def obj (ls ns : Array Json) (root : String) : Json :=
  Json.mkObj [("levels", .arr ls), ("nodes", .arr ns), ("root", .str root)]
private def a (xs : List Json) : Json := .arr xs.toArray
private def s : String → Json := .str

private partial def cloneApp : Expr → Expr
  | .app f a => .app (cloneApp f) (cloneApp a)
  | .lit (.natVal n) => .lit (.natVal n)
  | e => e


unsafe def main : IO Unit := do
  let n := Name.num (.str (.str .anonymous "private") "𐐀") (10^80)
  let .ok n2 := Codec.nameFromJson (Codec.nameToJson n) | throw <| IO.userError "name decode"
  check (n == n2) "name roundtrip"
  let u := Level.max (.succ (.param `u)) (.imax .zero (.param `v))
  let e := Expr.lam n (.sort u) (.app (.bvar 0) (.lit (.natVal (10^120)))) .strictImplicit
  let _ ← roundtrip e [`u, `v]
  let _ ← roundtrip (.forallE `x (.sort .zero) (.letE `y (.lit (.natVal 0)) (.lit (.strVal "λ\u0000")) (.bvar 0) true) .instImplicit)
  let raw : Substring.Raw := ⟨"α\nraw source 🦉", ⟨999⟩, ⟨1⟩⟩
  let syn : Syntax := .node (.synthetic ⟨500⟩ ⟨2⟩ true) n #[
    .missing,
    .atom (.original raw ⟨888⟩ raw ⟨3⟩) "atom",
    .ident .none raw n [.namespace n, .decl n ["field", "😀"]]]
  let md : MData := ⟨[
    (`dup, .ofString "hello"), (`dup, .ofBool true),
    (`name, .ofName n), (`nat, .ofNat (10^130)),
    (`int, .ofInt (-(10^90 : Int))), (`syntax, .ofSyntax syn) ]⟩
  let enc ← roundtrip (.mdata md (.proj `Prod 1 (.const n [.zero, u]))) [`u, `v]
  check (enc.strings.size == 1) "full source not deduplicated"
  bad (obj #[] #[a [s "bvar", s "0"]] "0")
  bad (obj #[] #[a [s "nat", s "01"]] "0")
  bad (obj #[] #[a [s "nat", s "1"], a [s "nat", s "1"]] "1")
  bad (obj #[] #[a [s "nat", s "1"], a [s "app", s "1", s "0"]] "1")
  bad (obj #[] #[a [s "nat", s "1"], a [s "nat", s "2"]] "1")
  bad (obj #[a [s "zero"]] #[a [s "nat", s "1"]] "0")
  bad (obj #[] #[a [s "nat", s "1"]] "9")
  check (isErr (Codec.encodeExpr (.mvar ⟨`m⟩))) "mvar accepted"
  check (isErr (Codec.encodeExpr (.sort (.mvar ⟨`u⟩)))) "level mvar accepted"
  check (isErr (Codec.decodeExpr enc.json #[] [`u, `v])) "missing source accepted"
  check (isErr (Codec.decodeExpr enc.json enc.strings [`u])) "undeclared parameter accepted"
  check (isErr (Codec.encodeExpr (.fvar ⟨`f⟩))) "fvar accepted"
  check (isErr (Codec.encodeExpr (.bvar 0))) "encode accepted unbound variable"
  let shared := Expr.bvar 0
  check (isErr (Codec.encodeExpr (.app (.lam `x (.sort .zero) shared .implicit) shared)))
    "shared bvar escaped scope"
  let _ ← roundtrip (.lam `x (.sort .zero) (.bvar 0) .implicit)
  bad (obj #[] #[a [s "nat", s "2"], a [s "nat", s "1"], a [s "app", s "1", s "0"]] "2")
  bad (obj #[] #[a [s "mdata", a [a [Codec.nameToJson `x, a [s "int", s "-0"]]], s "0"]] "0")
  check (isErr (Codec.decodeExpr enc.json (enc.strings.push ("bogus", "x")) [`u, `v]))
    "extra string accepted"
  let mut diamond : Expr := .lit (.natVal 1)
  for _ in [:30] do diamond := .app diamond diamond
  let amplified ← roundtrip diamond
  let .ok nodes := (amplified.json.getObjVal? "nodes").bind Json.getArr? |
    throw <| IO.userError "amplifier nodes missing"
  check (nodes.size == 31) "shared DAG was not compacted"
  let mut smaller : Expr := .lit (.natVal 1)
  for _ in [:8] do smaller := .app smaller smaller
  let shared ← roundtrip smaller
  let unshared ← roundtrip (cloneApp smaller)
  check (shared.json == unshared.json && shared.strings == unshared.strings)
    "pointer sharing changed canonical codec bytes"
  IO.println "CodecTest: passed"
