/-!
# `LakeportVirtual.Json` — Pure-Lean RFC 8259 JSON Encoder & Strict Parser

Self-contained, fuel-bounded (total, `decide`-compatible, zero `sorry`) JSON utilities used by
`LakeportVirtual.Chrome` and `LakeportVirtual.Motion` so:
* Request encoders properly escape every string (`"`, `\`, `\b`, `\f`, `\n`, `\r`, `\t`, and all
  ASCII control characters `< 0x20` as `\u00xx`), preventing JSON string injection.
* Response/event decoders genuinely parse JSON and reject malformed payloads instead of returning
  hardcoded placeholder success values.
-/
namespace LakeportVirtual

namespace Json

private def hexDigit (n : Nat) : Char :=
  match n % 16 with
  | 0 => '0' | 1 => '1' | 2 => '2' | 3 => '3'
  | 4 => '4' | 5 => '5' | 6 => '6' | 7 => '7'
  | 8 => '8' | 9 => '9' | 10 => 'a' | 11 => 'b'
  | 12 => 'c' | 13 => 'd' | 14 => 'e' | _ => 'f'

private def parseHexDigit (c : Char) : Option Nat :=
  let n := c.toNat
  if '0'.toNat ≤ n && n ≤ '9'.toNat then some (n - '0'.toNat)
  else if 'a'.toNat ≤ n && n ≤ 'f'.toNat then some (10 + (n - 'a'.toNat))
  else if 'A'.toNat ≤ n && n ≤ 'F'.toNat then some (10 + (n - 'A'.toNat))
  else none

private def escapeChar (c : Char) : String :=
  match c with
  | '"'  => "\\\""
  | '\\' => "\\\\"
  | '\n' => "\\n"
  | '\r' => "\\r"
  | '\t' => "\\t"
  | c =>
    let code := c.toNat
    if code == 0x08 then "\\b"
    else if code == 0x0c then "\\f"
    else if code < 0x20 then
      String.ofList ['\\', 'u', '0', '0', hexDigit (code / 16), hexDigit (code % 16)]
    else
      String.singleton c

/-- Escape a string per RFC 8259 without surrounding quotes. -/
def escapeString (s : String) : String :=
  s.toList.foldl (fun acc c => acc ++ escapeChar c) ""

/-- Encode a JSON string literal with surrounding double quotes and RFC 8259 escaping. -/
def quoteString (s : String) : String :=
  "\"" ++ escapeString s ++ "\""

/-- Parsed JSON number preserving exact integer value (when integral) and fixed-point milli-units. -/
structure Number where
  isIntegral : Bool
  intVal     : Int
  milliVal   : Int
  deriving Repr, DecidableEq, Inhabited

/-- Lightweight JSON AST. -/
inductive Value where
  | null
  | bool (b : Bool)
  | num (n : Number)
  | str (s : String)
  | arr (items : List Value)
  | obj (fields : List (String × Value))
  deriving Repr, Inhabited

private def isWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r'

private def skipWs : List Char → List Char
  | c :: cs => if isWs c then skipWs cs else c :: cs
  | [] => []

private def isDigit (c : Char) : Bool :=
  let n := c.toNat
  '0'.toNat ≤ n && n ≤ '9'.toNat

private def parseStringChars : Nat → List Char → List Char → Option (String × List Char)
  | 0, _, _ => none
  | _ + 1, [], _ => none
  | _ + 1, '"' :: rest, acc => some (String.ofList acc.reverse, rest)
  | fuel + 1, '\\' :: esc :: rest, acc =>
    match esc with
    | '"'  => parseStringChars fuel rest ('"' :: acc)
    | '\\' => parseStringChars fuel rest ('\\' :: acc)
    | '/'  => parseStringChars fuel rest ('/' :: acc)
    | 'b'  => parseStringChars fuel rest (Char.ofNat 0x08 :: acc)
    | 'f'  => parseStringChars fuel rest (Char.ofNat 0x0c :: acc)
    | 'n'  => parseStringChars fuel rest ('\n' :: acc)
    | 'r'  => parseStringChars fuel rest ('\r' :: acc)
    | 't'  => parseStringChars fuel rest ('\t' :: acc)
    | 'u'  =>
      match rest with
      | d1 :: d2 :: d3 :: d4 :: rest' =>
        match parseHexDigit d1, parseHexDigit d2, parseHexDigit d3, parseHexDigit d4 with
        | some h1, some h2, some h3, some h4 =>
          let code := h1 * 4096 + h2 * 256 + h3 * 16 + h4
          parseStringChars fuel rest' (Char.ofNat code :: acc)
        | _, _, _, _ => none
      | _ => none
    | _ => none
  | _ + 1, '\\' :: [], _ => none
  | fuel + 1, c :: rest, acc =>
    if c.toNat < 0x20 then none
    else parseStringChars fuel rest (c :: acc)

private def parseString (cs : List Char) : Option (String × List Char) :=
  match cs with
  | '"' :: rest => parseStringChars (rest.length + 1) rest []
  | _ => none

private def takeDigits : List Char → List Char → (List Char × List Char)
  | c :: cs, acc => if isDigit c then takeDigits cs (c :: acc) else (acc.reverse, c :: cs)
  | [], acc => (acc.reverse, [])

private def digitsToNat (ds : List Char) : Nat :=
  ds.foldl (fun acc c => acc * 10 + (c.toNat - '0'.toNat)) 0

private def fracToMilli (ds : List Char) : Nat :=
  match ds with
  | [] => 0
  | d1 :: [] => (d1.toNat - '0'.toNat) * 100
  | d1 :: d2 :: [] => (d1.toNat - '0'.toNat) * 100 + (d2.toNat - '0'.toNat) * 10
  | d1 :: d2 :: d3 :: _ =>
    (d1.toNat - '0'.toNat) * 100 + (d2.toNat - '0'.toNat) * 10 + (d3.toNat - '0'.toNat)

private def applyExp (n : Int) (expNeg : Bool) (expVal : Nat) : Int :=
  if expVal == 0 then n
  else if expVal > 12 then
    if expNeg then 0 else n
  else
    let factor : Int := Int.ofNat (10 ^ expVal)
    if expNeg then n / factor else n * factor

private def parseNumber (cs : List Char) : Option (Number × List Char) := do
  let (neg, rest0) := match cs with
    | '-' :: r => (true, r)
    | r => (false, r)
  let (intDigits, rest1) := takeDigits rest0 []
  match intDigits with
  | [] => none
  | '0' :: _ :: _ => none -- RFC 8259 forbids leading zeros
  | _ =>
    let intNat := digitsToNat intDigits
    let (hasFrac, fracMilli, rest2) ←
      match rest1 with
      | '.' :: afterDot =>
        let (fDigits, r) := takeDigits afterDot []
        if fDigits.isEmpty then none
        else some (true, fracToMilli fDigits, r)
      | r => some (false, 0, r)
    let (hasExp, expNeg, expVal, rest3) ←
      match rest2 with
      | 'e' :: afterE | 'E' :: afterE =>
        let (eNeg, afterSign) := match afterE with
          | '-' :: r => (true, r)
          | '+' :: r => (false, r)
          | r => (false, r)
        let (eDigits, r) := takeDigits afterSign []
        if eDigits.isEmpty then none
        else some (true, eNeg, digitsToNat eDigits, r)
      | r => some (false, false, 0, r)
    let rawMilli : Int := Int.ofNat (intNat * 1000 + fracMilli)
    let signedMilli := if neg then -rawMilli else rawMilli
    let finalMilli := if hasExp then applyExp signedMilli expNeg expVal else signedMilli
    let rawInt : Int := Int.ofNat intNat
    let signedInt := if neg then -rawInt else rawInt
    let finalInt := if hasExp then applyExp signedInt expNeg expVal else signedInt
    some ({ isIntegral := !hasFrac && !hasExp, intVal := finalInt, milliVal := finalMilli }, rest3)

mutual
  private def parseValue (fuel : Nat) (cs : List Char) : Option (Value × List Char) :=
    match fuel with
    | 0 => none
    | fuel' + 1 =>
      match skipWs cs with
      | 'n' :: 'u' :: 'l' :: 'l' :: rest => some (.null, rest)
      | 't' :: 'r' :: 'u' :: 'e' :: rest => some (.bool true, rest)
      | 'f' :: 'a' :: 'l' :: 's' :: 'e' :: rest => some (.bool false, rest)
      | '"' :: rest =>
        match parseString ('"' :: rest) with
        | some (s, rest') => some (.str s, rest')
        | none => none
      | '[' :: rest =>
        match skipWs rest with
        | ']' :: rest' => some (.arr [], rest')
        | rest' => parseArrayItems fuel' rest' []
      | '{' :: rest =>
        match skipWs rest with
        | '}' :: rest' => some (.obj [], rest')
        | rest' => parseObjectFields fuel' rest' []
      | c :: rest =>
        if c == '-' || isDigit c then
          match parseNumber (c :: rest) with
          | some (n, rest') => some (.num n, rest')
          | none => none
        else none
      | [] => none

  private def parseArrayItems (fuel : Nat) (cs : List Char) (acc : List Value) :
      Option (Value × List Char) :=
    match fuel with
    | 0 => none
    | fuel' + 1 =>
      match parseValue fuel' cs with
      | none => none
      | some (v, rest) =>
        match skipWs rest with
        | ',' :: rest' => parseArrayItems fuel' rest' (v :: acc)
        | ']' :: rest' => some (.arr (v :: acc).reverse, rest')
        | _ => none

  private def parseObjectFields (fuel : Nat) (cs : List Char) (acc : List (String × Value)) :
      Option (Value × List Char) :=
    match fuel with
    | 0 => none
    | fuel' + 1 =>
      match parseString (skipWs cs) with
      | none => none
      | some (k, rest1) =>
        match skipWs rest1 with
        | ':' :: rest2 =>
          match parseValue fuel' rest2 with
          | none => none
          | some (v, rest3) =>
            match skipWs rest3 with
            | ',' :: rest4 => parseObjectFields fuel' rest4 ((k, v) :: acc)
            | '}' :: rest4 => some (.obj ((k, v) :: acc).reverse, rest4)
            | _ => none
        | _ => none
end

/-- Parse a complete RFC 8259 JSON document, rejecting any trailing non-whitespace characters. -/
def parse (raw : String) : Option Value :=
  let cs := raw.toList
  match parseValue (cs.length + 2) cs with
  | some (v, rest) =>
    if (skipWs rest).isEmpty then some v else none
  | none => none

namespace Value

def getField? : Value → String → Option Value
  | .obj fields, key => (fields.find? (fun p => p.1 == key)).map Prod.snd
  | _, _ => none

def asBool? : Value → Option Bool
  | .bool b => some b
  | _ => none

def asString? : Value → Option String
  | .str s => some s
  | _ => none

def asInt? : Value → Option Int
  | .num n => some n.intVal
  | _ => none

def asNat? : Value → Option Nat
  | .num n => if n.intVal ≥ 0 then some n.intVal.toNat else none
  | _ => none

def asMilli? : Value → Option Int
  | .num n => some n.milliVal
  | _ => none

def getBool? (v : Value) (key : String) : Option Bool :=
  (v.getField? key).bind asBool?

def getString? (v : Value) (key : String) : Option String :=
  (v.getField? key).bind asString?

def getInt? (v : Value) (key : String) : Option Int :=
  (v.getField? key).bind asInt?

def getNat? (v : Value) (key : String) : Option Nat :=
  (v.getField? key).bind asNat?

def getMilli? (v : Value) (key : String) : Option Int :=
  (v.getField? key).bind asMilli?

end Value

end Json

end LakeportVirtual
