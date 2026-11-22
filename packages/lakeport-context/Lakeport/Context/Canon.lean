import Lean.Data.Json.Basic
import Lean.Data.Json.Parser

namespace Lakeport.Context.Canon

open Lean

private def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

private def hexByte (n : Nat) : String :=
  String.singleton (hexDigit (n / 16)) ++ String.singleton (hexDigit (n % 16))

private def quoted (s : String) : String := Id.run do
  let mut out := "\""
  for c in s.toList do
    let n := c.toNat
    if n == 34 then out := out ++ "\\\""
    else if n == 92 then out := out ++ "\\\\"
    else if n < 32 then out := out ++ "\\u00" ++ hexByte n
    else out := out.push c
  return out ++ "\""

private partial def encodeCore : Json → Except String String
  | .null => .ok "null"
  | .bool true => .ok "true"
  | .bool false => .ok "false"
  | .num _ => .error "JSON numbers are forbidden"
  | .str s => .ok (quoted s)
  | .arr xs => do
      let mut parts := #[]
      for x in xs do parts := parts.push (← encodeCore x)
      return "[" ++ String.intercalate "," parts.toList ++ "]"
  | .obj fields => do
      let mut parts := #[]
      for (k, v) in fields.toList do
        if !k.toList.all (fun c => c.toNat < 128) then
          throw "JSON object keys must be ASCII"
        parts := parts.push (quoted k ++ ":" ++ (← encodeCore v))
      return "{" ++ String.intercalate "," parts.toList ++ "}"

/-- Canonical UTF-8 JSON text. Object maps cannot contain duplicate keys by construction. -/
def encode (j : Json) : Except String String := encodeCore j

private def byte (b : ByteArray) (i : Nat) : Nat := (b[i]!).toNat
private def ws (n : Nat) : Bool := n == 32 || n == 9 || n == 10 || n == 13

private partial def skipWs (b : ByteArray) (i : Nat) : Nat :=
  if i < b.size && ws (byte b i) then skipWs b (i+1) else i

private def hexValue (n : Nat) : Option Nat :=
  if n >= 48 && n <= 57 then some (n-48)
  else if n >= 65 && n <= 70 then some (n-55)
  else if n >= 97 && n <= 102 then some (n-87)
  else none

private def hex4 (b : ByteArray) (i : Nat) : Except String Nat := do
  if i+4 > b.size then throw "short Unicode escape"
  let mut n := 0
  for j in [:4] do
    let some h := hexValue (byte b (i+j)) | throw "invalid Unicode escape"
    n := 16*n+h
  return n

private partial def scanString (b : ByteArray) (start : Nat) : Except String (String × Nat) := do
  if byte b start != 34 then throw "expected JSON string"
  let mut i := start+1
  while i < b.size do
    let c := byte b i
    if c == 34 then
      let some token := String.fromUTF8? (b.extract start (i+1)) |
        throw "invalid UTF-8 in JSON string"
      match Json.parse token with
      | .ok (.str s) => return (s, i+1)
      | .ok _ => throw "invalid JSON string"
      | .error e => throw e
    if c < 32 then throw "unescaped control in JSON string"
    if c == 92 then
      if i+1 >= b.size then throw "short JSON escape"
      let e := byte b (i+1)
      if e == 117 then
        let u ← hex4 b (i+2)
        if u >= 0xDC00 && u <= 0xDFFF then throw "lone low surrogate"
        if u >= 0xD800 && u <= 0xDBFF then
          if i+12 > b.size || byte b (i+6) != 92 || byte b (i+7) != 117 then
            throw "lone high surrogate"
          let lo ← hex4 b (i+8)
          if lo < 0xDC00 || lo > 0xDFFF then throw "lone high surrogate"
          i := i+12
        else i := i+6
      else if e == 34 || e == 92 || e == 47 || e == 98 || e == 102 ||
              e == 110 || e == 114 || e == 116 then i := i+2
      else throw "invalid JSON escape"
    else i := i+1
  throw "unterminated JSON string"

private def literal (b : ByteArray) (i : Nat) (s : String) : Except String Nat := do
  let t := s.toUTF8
  if i+t.size > b.size then throw "short JSON literal"
  for j in [:t.size] do
    if byte b (i+j) != byte t j then throw "invalid JSON literal"
  return i+t.size

private partial def value (b : ByteArray) (pos : Nat) : Except String (Json × Nat) := do
  let i := skipWs b pos
  if i >= b.size then throw "missing JSON value"
  match byte b i with
  | 34 =>
      let (s, j) ← scanString b i
      return (.str s, j)
  | 91 =>
      let mut j := skipWs b (i+1)
      let mut xs := #[]
      if j < b.size && byte b j == 93 then return (.arr xs, j+1)
      repeat
        let (x, next) ← value b j
        xs := xs.push x
        j := skipWs b next
        if j >= b.size then throw "unterminated JSON array"
        if byte b j == 93 then return (.arr xs, j+1)
        if byte b j != 44 then throw "expected array comma"
        j := skipWs b (j+1)
  | 123 =>
      let mut j := skipWs b (i+1)
      let mut fields : Std.TreeMap.Raw String Json := ∅
      if j < b.size && byte b j == 125 then return (.obj fields, j+1)
      repeat
        let (k, next) ← scanString b j
        if !k.toList.all (fun c => c.toNat < 128) then throw "JSON object keys must be ASCII"
        if fields.contains k then throw "duplicate JSON object key"
        j := skipWs b next
        if j >= b.size || byte b j != 58 then throw "expected object colon"
        let (v, next) ← value b (j+1)
        fields := fields.insert k v
        j := skipWs b next
        if j >= b.size then throw "unterminated JSON object"
        if byte b j == 125 then return (.obj fields, j+1)
        if byte b j != 44 then throw "expected object comma"
        j := skipWs b (j+1)
  | 116 => return (.bool true, ← literal b i "true")
  | 102 => return (.bool false, ← literal b i "false")
  | 110 => return (.null, ← literal b i "null")
  | _ => throw "invalid JSON value or forbidden number"

/-- Strict JSON parser preserving duplicate-key rejection before map construction. -/
def parse (s : String) : Except String Json := do
  let b := s.toUTF8
  let (j, i) ← value b 0
  if skipWs b i != b.size then throw "trailing JSON input"
  return j

/-- Parse raw file/request bytes, rejecting malformed UTF-8 before JSON decoding. -/
def parseBytes (b : ByteArray) : Except String Json := do
  let some s := String.fromUTF8? b | throw "invalid UTF-8"
  parse s

/-- Stored JSON files must exactly match their canonical reencoding. -/
def parseCanonicalBytes (b : ByteArray) : Except String Json := do
  let j ← parseBytes b
  if (← encode j).toUTF8 != b then throw "noncanonical JSON bytes"
  return j

/-- The natural-number text format used by the context schema. -/
def natString (s : String) : Except String Nat := do
  let cs := s.toList
  if cs.isEmpty then throw "empty natural number"
  if cs.length > 1 && cs.head! == '0' then throw "leading zero"
  let mut n := 0
  for c in cs do
    if c < '0' || c > '9' then throw "invalid natural number"
    n := n*10 + c.toNat - 48
  return n

private def ror (x : UInt32) (n : Nat) : UInt32 :=
  (x >>> UInt32.ofNat n) ||| (x <<< UInt32.ofNat (32-n))

private def constants : Array UInt32 := #[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2]

private def initial : Array UInt32 := #[
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]

private def word (b : ByteArray) (i : Nat) : UInt32 :=
  (UInt32.ofNat (byte b i) <<< 24) |||
  (UInt32.ofNat (byte b (i+1)) <<< 16) |||
  (UInt32.ofNat (byte b (i+2)) <<< 8) |||
  UInt32.ofNat (byte b (i+3))

/-- Pure Lean SHA-256, encoded as lowercase hexadecimal. -/
def sha256 (input : ByteArray) : String := Id.run do
  let bitLen : UInt64 := UInt64.ofNat input.size * 8
  let mut b := input.push 0x80
  while b.size % 64 != 56 do b := b.push 0
  for shift in [56, 48, 40, 32, 24, 16, 8, 0] do
    b := b.push (UInt8.ofNat ((bitLen >>> UInt64.ofNat shift).toNat % 256))
  let mut h := initial
  for chunk in [:b.size / 64] do
    let mut w : Array UInt32 := Array.replicate 64 0
    for i in [:16] do w := w.set! i (word b (chunk*64+i*4))
    for i in [16:64] do
      let x := w[i-15]!
      let y := w[i-2]!
      let s0 := ror x 7 ^^^ ror x 18 ^^^ (x >>> 3)
      let s1 := ror y 17 ^^^ ror y 19 ^^^ (y >>> 10)
      w := w.set! i (w[i-16]! + s0 + w[i-7]! + s1)
    let mut a := h[0]!
    let mut c1 := h[1]!
    let mut c2 := h[2]!
    let mut c3 := h[3]!
    let mut c4 := h[4]!
    let mut c5 := h[5]!
    let mut c6 := h[6]!
    let mut c7 := h[7]!
    for i in [:64] do
      let s1 := ror c4 6 ^^^ ror c4 11 ^^^ ror c4 25
      let ch := (c4 &&& c5) ^^^ (~~~c4 &&& c6)
      let t1 := c7 + s1 + ch + constants[i]! + w[i]!
      let s0 := ror a 2 ^^^ ror a 13 ^^^ ror a 22
      let maj := (a &&& c1) ^^^ (a &&& c2) ^^^ (c1 &&& c2)
      let t2 := s0 + maj
      c7 := c6
      c6 := c5
      c5 := c4
      c4 := c3 + t1
      c3 := c2
      c2 := c1
      c1 := a
      a := t1 + t2
    h := #[h[0]! + a, h[1]! + c1, h[2]! + c2, h[3]! + c3,
           h[4]! + c4, h[5]! + c5, h[6]! + c6, h[7]! + c7]
  let mut out := ""
  for x in h do
    for shift in [24, 16, 8, 0] do
      out := out ++ hexByte ((x >>> UInt32.ofNat shift).toNat % 256)
  return out

/-- Domain-separated canonical JSON identity. -/
def hashJson (tag : String) (j : Json) : Except String String := do
  let canonical ← encode j
  return sha256 (("lakeport.context.v1/" ++ tag ++ "\n" ++ canonical).toUTF8)

end Lakeport.Context.Canon
