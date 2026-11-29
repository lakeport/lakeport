/-!
# `LakeportJson.Types` — Lossless `JsonNumber`, `Json`, `JsonError`, and Core Accessors

Pure Lean 4.35 (`Init` only) core data types for RFC 8259 JSON with zero `Float`s,
ensuring 100% bit-identical behavior across 32-bit Wasm (`wasm32`) and 64-bit Native targets.
-/

namespace LakeportJson

/-- Specific category of JSON lexical, grammatical, UTF-8, or schema/codec error. -/
inductive JsonErrorKind where
  | unexpectedEof
  | unexpectedToken
  | trailingBytes
  | invalidEscape
  | invalidUnicodeEscape
  | loneSurrogate
  | unescapedControlChar
  | invalidUtf8
  | invalidNumber
  | numberOutOfRange
  | maxDepthExceeded
  | missingField (key : String)
  | indexOutOfBounds (index : Nat) (size : Nat)
  | typeMismatch (expected : String) (actual : String)
  | custom (reason : String)
  deriving Repr, DecidableEq, BEq, Inhabited

instance : ToString JsonErrorKind where
  toString
    | .unexpectedEof => "unexpected end of input"
    | .unexpectedToken => "unexpected token"
    | .trailingBytes => "trailing bytes after JSON value"
    | .invalidEscape => "invalid string escape sequence"
    | .invalidUnicodeEscape => "invalid \\uXXXX hex escape"
    | .loneSurrogate => "unpaired UTF-16 surrogate escape"
    | .unescapedControlChar => "unescaped ASCII control character in string"
    | .invalidUtf8 => "invalid UTF-8 byte sequence"
    | .invalidNumber => "invalid JSON number"
    | .numberOutOfRange => "JSON number or exponent out of range"
    | .maxDepthExceeded => "maximum nesting depth exceeded"
    | .missingField k => s!"missing object field '{k}'"
    | .indexOutOfBounds i sz => s!"array index {i} out of bounds (size {sz})"
    | .typeMismatch exp act => s!"expected {exp}, got {act}"
    | .custom r => r

/-- Structured JSON error with exact 0-based byte `offset` and 1-based `(line, col)`. -/
structure JsonError where
  kind : JsonErrorKind
  message : String
  offset : Nat := 0
  line : Nat := 1
  col : Nat := 1
  deriving Repr, DecidableEq, BEq, Inhabited

instance : ToString JsonError where
  toString e :=
    s!"JSON error at line {e.line}, col {e.col} (offset {e.offset}): {e.message}"

/-- Total, panic-free byte lookup on `ByteArray` (returns `0` when out of bounds). -/
@[inline] def byteAt (bs : ByteArray) (i : Nat) : UInt8 :=
  if h : i < bs.size then bs[i] else 0

namespace JsonError

def computeLineColLoop (bs : ByteArray) (fuel i limit line col : Nat) : Nat × Nat :=
  match fuel with
  | 0 => (line, col)
  | fuel + 1 =>
    if i < limit then
      if (byteAt bs i) == 0x0A then
        computeLineColLoop bs fuel (i + 1) limit (line + 1) 1
      else
        computeLineColLoop bs fuel (i + 1) limit line (col + 1)
    else
      (line, col)

/-- Compute 1-based `(line, col)` for `offset` inside `bs` lazily on error paths. -/
def computeLineCol (bs : ByteArray) (offset : Nat) : Nat × Nat :=
  let limit := Nat.min offset bs.size
  computeLineColLoop bs limit 0 limit 1 1

/-- Construct a `JsonError` at an exact byte `offset` in `bs`. -/
def atOffset (bs : ByteArray) (offset : Nat) (kind : JsonErrorKind) (message : String := toString kind) : JsonError :=
  let (line, col) := computeLineCol bs offset
  { kind, message, offset, line, col }

/-- Construct a codec/accessor error not tied to a raw byte buffer. -/
def mkCodec (kind : JsonErrorKind) (message : String := toString kind) : JsonError :=
  { kind, message, offset := 0, line := 1, col := 1 }

end JsonError

/--
Lossless base-10 JSON number representing `mantissa * 10 ^ (-exponent)`.
Zero `Float` dependence guarantees bit-identical semantics on `wasm32` and 64-bit targets.
-/
structure JsonNumber where
  mantissa : Int
  exponent : Nat := 0
  deriving Repr, DecidableEq, BEq, Inhabited, Ord

namespace JsonNumber

/-- Zero JSON number (`0`). -/
def zero : JsonNumber := { mantissa := 0, exponent := 0 }

/-- Construct an integer `JsonNumber` from a `Nat` (`exponent = 0`). -/
@[inline] def fromNat (n : Nat) : JsonNumber :=
  { mantissa := Int.ofNat n, exponent := 0 }

/-- Construct an integer `JsonNumber` from an `Int` (`exponent = 0`). -/
@[inline] def fromInt (i : Int) : JsonNumber :=
  { mantissa := i, exponent := 0 }

/-- Strip redundant trailing decimal zeros (`{150, 1} -> {15, 0}`, `{0, k} -> {0, 0}`). -/
def normalizeAux : Int → Nat → JsonNumber
  | m, 0 => { mantissa := m, exponent := 0 }
  | m, e + 1 =>
    if m == 0 then
      { mantissa := 0, exponent := 0 }
    else if m % 10 == 0 then
      normalizeAux (m / 10) e
    else
      { mantissa := m, exponent := e + 1 }

/-- Normalize `n` by removing trailing fractional zeros (`1.50` → `1.5`, `0.00` → `0`). -/
def normalize (n : JsonNumber) : JsonNumber :=
  if n.exponent == 0 then n else normalizeAux n.mantissa n.exponent

/-- Semantic numerical equivalence (`1.50 == 1.5`, `-0.0 == 0`). -/
def equiv (a b : JsonNumber) : Bool :=
  a.normalize == b.normalize

/-- Extract exact `Int` if `n` has no non-zero fractional digits. -/
def toInt? (n : JsonNumber) : Option Int :=
  let norm := n.normalize
  if norm.exponent == 0 then some norm.mantissa else none

/-- Extract exact `Nat` if `n` is a non-negative integer. -/
def toNat? (n : JsonNumber) : Option Nat :=
  match n.toInt? with
  | some i => if i ≥ 0 then some i.toNat else none
  | none => none

/-- Convert `n : Nat` into non-empty ASCII digit bytes (`0x30 .. 0x39`), bounded by `fuel`. -/
def natToDigitBytesAux (fuel : Nat) (n : Nat) (acc : List UInt8) : List UInt8 :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    let d : UInt8 := UInt8.ofNat (0x30 + (n % 10))
    let q : Nat := n / 10
    if q = 0 then d :: acc
    else natToDigitBytesAux fuel q (d :: acc)

def natToDigitBytes (n : Nat) : List UInt8 :=
  natToDigitBytesAux (n + 1) n []

/-- Convert `n : Nat` into non-empty ASCII digit characters (`'0' .. '9'`). -/
def natToDigitCharsAux (fuel : Nat) (n : Nat) (acc : List Char) : List Char :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    let d : Char := Char.ofNat (0x30 + (n % 10))
    let q : Nat := n / 10
    if q = 0 then d :: acc
    else natToDigitCharsAux fuel q (d :: acc)

def natToDigitChars (n : Nat) : List Char :=
  natToDigitCharsAux (n + 1) n []

/-- Canonical RFC 8259 character list representation of `n`. -/
def toChars (n : JsonNumber) : List Char :=
  let neg : List Char := if n.mantissa < 0 then ['-'] else []
  let digits : List Char := natToDigitChars n.mantissa.natAbs
  if n.exponent = 0 then
    neg ++ digits
  else
    let len := digits.length
    if len ≤ n.exponent then
      neg ++ ('0' :: '.' :: (List.replicate (n.exponent - len) '0' ++ digits))
    else
      let splitIdx := len - n.exponent
      neg ++ (digits.take splitIdx ++ ('.' :: digits.drop splitIdx))

/-- Canonical RFC 8259 decimal string representation of `n`. -/
def toString (n : JsonNumber) : String :=
  String.ofList n.toChars

instance : ToString JsonNumber where
  toString := JsonNumber.toString

/-- Canonical RFC 8259 UTF-8 byte list of `n`. -/
def toByteList (n : JsonNumber) : List UInt8 :=
  let neg : List UInt8 := if n.mantissa < 0 then [0x2D] else []
  let digits : List UInt8 := natToDigitBytes n.mantissa.natAbs
  if n.exponent = 0 then
    neg ++ digits
  else
    let len := digits.length
    if len ≤ n.exponent then
      neg ++ (0x30 :: 0x2E :: (List.replicate (n.exponent - len) 0x30 ++ digits))
    else
      let splitIdx := len - n.exponent
      neg ++ (digits.take splitIdx ++ (0x2E :: digits.drop splitIdx))

end JsonNumber

/-! ## RFC 8259 Number Parsing (Pure `ByteArray` & `List UInt8`) -/

/-- Maximum magnitude of explicit scientific `e`/`E` exponent to prevent memory DoS. -/
def maxScientificExponent : Nat := 20000

@[inline] def isDigitByte (b : UInt8) : Bool :=
  0x30 ≤ b && b ≤ 0x39

/-- Parse remaining integer digits from a byte list, returning `(acc, rest)`. -/
def parseDigitsPrefix : List UInt8 → Nat → Nat × List UInt8
  | [], acc => (acc, [])
  | b :: bs, acc =>
    if isDigitByte b then
      parseDigitsPrefix bs (acc * 10 + (b.toNat - 0x30))
    else
      (acc, b :: bs)

/-- Count & accumulate fractional digits, returning `(acc, fracCount, rest)`. -/
def parseFracDigitsPrefix : List UInt8 → Nat → Nat → Nat × Nat × List UInt8
  | [], acc, cnt => (acc, cnt, [])
  | b :: bs, acc, cnt =>
    if isDigitByte b then
      parseFracDigitsPrefix bs (acc * 10 + (b.toNat - 0x30)) (cnt + 1)
    else
      (acc, cnt, b :: bs)

/-- Apply optional scientific notation shift `sciSign * sciMag` to `(neg, mag, fracLen)`. -/
def finalizeNumber (neg : Bool) (mag : Nat) (fracLen : Nat) (hasSci : Bool) (sciNeg : Bool) (sciMag : Nat) :
    Except JsonErrorKind JsonNumber :=
  if !hasSci then
    let m : Int := if neg then -(Int.ofNat mag) else Int.ofNat mag
    .ok { mantissa := m, exponent := fracLen }
  else if sciMag > maxScientificExponent then
    .error .numberOutOfRange
  else if sciNeg then
    let m : Int := if neg then -(Int.ofNat mag) else Int.ofNat mag
    .ok { mantissa := m, exponent := fracLen + sciMag }
  else if sciMag ≤ fracLen then
    let m : Int := if neg then -(Int.ofNat mag) else Int.ofNat mag
    .ok { mantissa := m, exponent := fracLen - sciMag }
  else
    let shift := sciMag - fracLen
    let scaled := mag * (10 ^ shift)
    let m : Int := if neg then -(Int.ofNat scaled) else Int.ofNat scaled
    .ok { mantissa := m, exponent := 0 }

/-- Reference & standalone RFC 8259 number parser on a byte list (exact full-token match). -/
def parseJsonNumberByteList (xs : List UInt8) : Except JsonErrorKind JsonNumber :=
  let (neg, afterSign) :=
    match xs with
    | 0x2D :: rest => (true, rest)
    | _ => (false, xs)
  match afterSign with
  | [] => .error .invalidNumber
  | b0 :: rest0 =>
    if !isDigitByte b0 then
      .error .invalidNumber
    else
      let intRes : Except JsonErrorKind (Nat × List UInt8) :=
        if b0 == 0x30 then
          match rest0 with
          | b1 :: _ => if isDigitByte b1 then .error .invalidNumber else .ok (0, rest0)
          | [] => .ok (0, [])
        else
          .ok (parseDigitsPrefix rest0 (b0.toNat - 0x30))
      match intRes with
      | .error k => .error k
      | .ok (intVal, afterInt) =>
        let fracRes : Except JsonErrorKind (Nat × Nat × List UInt8) :=
          match afterInt with
          | 0x2E :: f0 :: frest =>
            if isDigitByte f0 then
              .ok (parseFracDigitsPrefix frest (intVal * 10 + (f0.toNat - 0x30)) 1)
            else
              .error .invalidNumber
          | 0x2E :: [] => .error .invalidNumber
          | _ => .ok (intVal, 0, afterInt)
        match fracRes with
        | .error k => .error k
        | .ok (fullMag, fracLen, afterFrac) =>
          match afterFrac with
          | [] => finalizeNumber neg fullMag fracLen false false 0
          | expCh :: expRest =>
            if expCh == 0x65 || expCh == 0x45 then
              let (sciNeg, sciDigits) :=
                match expRest with
                | 0x2D :: r => (true, r)
                | 0x2B :: r => (false, r)
                | r => (false, r)
              match sciDigits with
              | [] => .error .invalidNumber
              | s0 :: srest =>
                if !isDigitByte s0 then
                  .error .invalidNumber
                else
                  let (sciMag, trailing) := parseDigitsPrefix srest (s0.toNat - 0x30)
                  match trailing with
                  | [] => finalizeNumber neg fullMag fracLen true sciNeg sciMag
                  | _ => .error .invalidNumber
            else
              .error .invalidNumber

def scanIntDigitsLoop (bs : ByteArray) (fuel pos limit mag : Nat) : Nat × Nat :=
  match fuel with
  | 0 => (mag, pos)
  | fuel + 1 =>
    if pos < limit && isDigitByte ((byteAt bs pos)) then
      scanIntDigitsLoop bs fuel (pos + 1) limit (mag * 10 + (((byteAt bs pos)).toNat - 0x30))
    else
      (mag, pos)

def scanFracDigitsLoop (bs : ByteArray) (fuel pos limit mag fracLen : Nat) : Nat × Nat × Nat :=
  match fuel with
  | 0 => (mag, fracLen, pos)
  | fuel + 1 =>
    if pos < limit && isDigitByte ((byteAt bs pos)) then
      scanFracDigitsLoop bs fuel (pos + 1) limit
        (mag * 10 + (((byteAt bs pos)).toNat - 0x30)) (fracLen + 1)
    else
      (mag, fracLen, pos)

def scanExpDigitsLoop (bs : ByteArray) (fuel pos limit sciMag : Nat) : Nat × Nat :=
  match fuel with
  | 0 => (sciMag, pos)
  | fuel + 1 =>
    if pos < limit && isDigitByte ((byteAt bs pos)) then
      let d := ((byteAt bs pos)).toNat - 0x30
      let nextSci := if sciMag ≤ maxScientificExponent then sciMag * 10 + d else sciMag
      scanExpDigitsLoop bs fuel (pos + 1) limit nextSci
    else
      (sciMag, pos)

/--
In-place zero-allocation RFC 8259 number scanner on `bs : ByteArray` starting at `start` up to `stop`.
Stops at the end of the number token and returns `(JsonNumber, nextPos)`.
-/
def scanJsonNumberBytes (bs : ByteArray) (start stop : Nat) : Except (Nat × JsonErrorKind) (JsonNumber × Nat) :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then
    .error (start, .invalidNumber)
  else
    let (neg, pos0) :=
      if (byteAt bs start) == 0x2D then (true, start + 1) else (false, start)
    if pos0 ≥ limit then
      .error (start, .invalidNumber)
    else
      let b0 := (byteAt bs pos0)
      if !isDigitByte b0 then
        .error (pos0, .invalidNumber)
      else
        let intStep : Except (Nat × JsonErrorKind) (Nat × Nat) :=
          if b0 == 0x30 then
            let p1 := pos0 + 1
            if p1 < limit && isDigitByte ((byteAt bs p1)) then
              .error (p1, .invalidNumber)
            else
              .ok (0, p1)
          else
            let p1 := pos0 + 1
            .ok (scanIntDigitsLoop bs (limit - p1) p1 limit (b0.toNat - 0x30))
        match intStep with
        | .error e => .error e
        | .ok (mag0, pos1) =>
          let fracStep : Except (Nat × JsonErrorKind) (Nat × Nat × Nat) :=
            if pos1 < limit && (byteAt bs pos1) == 0x2E then
              let p2 := pos1 + 1
              if p2 ≥ limit || !isDigitByte ((byteAt bs p2)) then
                .error (p2, .invalidNumber)
              else
                .ok (scanFracDigitsLoop bs (limit - p2) p2 limit mag0 0)
            else
              .ok (mag0, 0, pos1)
          match fracStep with
          | .error e => .error e
          | .ok (mag1, fracLen, pos2) =>
            let sciStep : Except (Nat × JsonErrorKind) (Bool × Bool × Nat × Nat) :=
              if pos2 < limit && ((byteAt bs pos2) == 0x65 || (byteAt bs pos2) == 0x45) then
                let p3 := pos2 + 1
                let (sciNeg, p4) :=
                  if p3 < limit && ((byteAt bs p3) == 0x2D || (byteAt bs p3) == 0x2B) then
                    ((byteAt bs p3) == 0x2D, p3 + 1)
                  else
                    (false, p3)
                if p4 ≥ limit || !isDigitByte ((byteAt bs p4)) then
                  .error (p4, .invalidNumber)
                else
                  let (sciMag, p5) := scanExpDigitsLoop bs (limit - p4) p4 limit 0
                  .ok (true, sciNeg, sciMag, p5)
              else
                .ok (false, false, 0, pos2)
            match sciStep with
            | .error e => .error e
            | .ok (hasSci, sciNeg, sciMag, pos3) =>
              match finalizeNumber neg mag1 fracLen hasSci sciNeg sciMag with
              | .ok num => .ok (num, pos3)
              | .error k => .error (start, k)

/-- Parse an exact `ByteArray` slice `[start, stop)` as a JSON number. -/
def parseJsonNumberBytes (bs : ByteArray) (start : Nat := 0) (stop : Nat := bs.size) : Except JsonError JsonNumber :=
  let limit := Nat.min stop bs.size
  match scanJsonNumberBytes bs start limit with
  | .error (off, k) => .error (JsonError.atOffset bs off k)
  | .ok (num, nextPos) =>
    if nextPos == limit then .ok num
    else .error (JsonError.atOffset bs nextPos .invalidNumber)

/-- Parse a standalone string `s` as an RFC 8259 `JsonNumber`. -/
def parseJsonNumber (s : String) : Except JsonError JsonNumber :=
  match parseJsonNumberByteList s.toUTF8.data.toList with
  | .ok n => .ok n
  | .error k => .error (JsonError.atOffset s.toUTF8 0 k)

/-! ## Core `Json` AST -/

/-- RFC 8259 JSON value AST. -/
inductive Json where
  | null : Json
  | bool (b : Bool) : Json
  | num (n : JsonNumber) : Json
  | str (s : String) : Json
  | arr (elems : Array Json) : Json
  | obj (fields : Array (String × Json)) : Json
  deriving Repr, Inhabited

mutual
def Json.decEq : (a b : Json) → Decidable (a = b)
  | .null, .null => isTrue rfl
  | .bool a, .bool b =>
    match _root_.decEq a b with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq; contradiction)
  | .num a, .num b =>
    match _root_.decEq a b with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq; contradiction)
  | .str a, .str b =>
    match _root_.decEq a b with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq; contradiction)
  | .arr a, .arr b =>
    match Json.decEqList a.toList b.toList with
    | isTrue h => isTrue (by cases a; cases b; simp at h; subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq with hab; subst hab; exact h rfl)
  | .obj a, .obj b =>
    match Json.decEqFields a.toList b.toList with
    | isTrue h => isTrue (by cases a; cases b; simp at h; subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq with hab; subst hab; exact h rfl)
  | .null, .bool _ | .null, .num _ | .null, .str _ | .null, .arr _ | .null, .obj _
  | .bool _, .null | .bool _, .num _ | .bool _, .str _ | .bool _, .arr _ | .bool _, .obj _
  | .num _, .null | .num _, .bool _ | .num _, .str _ | .num _, .arr _ | .num _, .obj _
  | .str _, .null | .str _, .bool _ | .str _, .num _ | .str _, .arr _ | .str _, .obj _
  | .arr _, .null | .arr _, .bool _ | .arr _, .num _ | .arr _, .str _ | .arr _, .obj _
  | .obj _, .null | .obj _, .bool _ | .obj _, .num _ | .obj _, .str _ | .obj _, .arr _ =>
    isFalse (by intro h; cases h)

def Json.decEqList : (a b : List Json) → Decidable (a = b)
  | [], [] => isTrue rfl
  | x :: xs, y :: ys =>
    match Json.decEq x y, Json.decEqList xs ys with
    | isTrue h1, isTrue h2 => isTrue (by subst h1 h2; rfl)
    | isFalse h1, _ => isFalse (by intro h; injection h; contradiction)
    | _, isFalse h2 => isFalse (by intro h; injection h; contradiction)
  | [], _ :: _ | _ :: _, [] => isFalse (by intro h; cases h)

def Json.decEqFields : (a b : List (String × Json)) → Decidable (a = b)
  | [], [] => isTrue rfl
  | (k1, v1) :: xs, (k2, v2) :: ys =>
    match _root_.decEq k1 k2, Json.decEq v1 v2, Json.decEqFields xs ys with
    | isTrue hk, isTrue hv, isTrue hxs => isTrue (by subst hk hv hxs; rfl)
    | isFalse hk, _, _ => isFalse (by intro h; injection h with hp _; injection hp; contradiction)
    | _, isFalse hv, _ => isFalse (by intro h; injection h with hp _; injection hp; contradiction)
    | _, _, isFalse hxs => isFalse (by intro h; injection h; contradiction)
  | [], _ :: _ | _ :: _, [] => isFalse (by intro h; cases h)
end

instance : DecidableEq Json := Json.decEq

instance : BEq Json where
  beq a b := decide (a = b)

instance {ε α : Type u} [DecidableEq ε] [DecidableEq α] : DecidableEq (Except ε α)
  | .ok a, .ok b =>
    match decEq a b with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq; contradiction)
  | .error e1, .error e2 =>
    match decEq e1 e2 with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (by intro heq; injection heq; contradiction)
  | .ok _, .error _ => isFalse (by intro h; cases h)
  | .error _, .ok _ => isFalse (by intro h; cases h)

namespace Json

/-- Construct a JSON object from a list of `(key, value)` pairs. -/
@[inline] def mkObj (fields : List (String × Json)) : Json :=
  .obj fields.toArray

/-- Construct a JSON integer from `Nat`. -/
@[inline] def nat (n : Nat) : Json :=
  .num (JsonNumber.fromNat n)

/-- Construct a JSON integer from `Int`. -/
@[inline] def int (i : Int) : Json :=
  .num (JsonNumber.fromInt i)

/-- Human-readable JSON type name for diagnostics. -/
def kindName : Json → String
  | .null => "null"
  | .bool _ => "boolean"
  | .num _ => "number"
  | .str _ => "string"
  | .arr _ => "array"
  | .obj _ => "object"

/-- True iff the JSON value is `.null`. -/
@[inline] def isNull : Json → Bool
  | .null => true
  | _ => false

/-- Extract `Bool` if the value is `.bool`, otherwise `none`. -/
@[inline] def asBool? : Json → Option Bool
  | .bool b => some b
  | _ => none

/-- Extract `String` if the value is `.str`, otherwise `none`. -/
@[inline] def asString? : Json → Option String
  | .str s => some s
  | _ => none

/-- Extract `JsonNumber` if the value is `.num`, otherwise `none`. -/
@[inline] def asNum? : Json → Option JsonNumber
  | .num n => some n
  | _ => none

/-- Extract exact `Int` if the value is an integral `.num`, otherwise `none`. -/
@[inline] def asInt? : Json → Option Int
  | .num n => n.toInt?
  | _ => none

/-- Extract exact `Nat` if the value is a non-negative integral `.num`, otherwise `none`. -/
@[inline] def asNat? : Json → Option Nat
  | .num n => n.toNat?
  | _ => none

/-- Extract `Array Json` if the value is `.arr`, otherwise `none`. -/
@[inline] def asArr? : Json → Option (Array Json)
  | .arr xs => some xs
  | _ => none

/-- Extract object field array `Array (String × Json)` if the value is `.obj`, otherwise `none`. -/
@[inline] def asObj? : Json → Option (Array (String × Json))
  | .obj fs => some fs
  | _ => none

/-- Look up field `k` in a JSON object, returning `none` if not an object or missing. -/
def field? (j : Json) (k : String) : Option Json :=
  match j with
  | .obj fields =>
    Id.run do
      for (fk, fv) in fields do
        if fk == k then
          return some fv
      return none
  | _ => none

/-- Look up required field `k` in a JSON object. -/
def field (j : Json) (k : String) : Except JsonError Json :=
  match j with
  | .obj fields =>
    Id.run do
      for (fk, fv) in fields do
        if fk == k then
          return .ok fv
      return .error (JsonError.mkCodec (.missingField k))
  | other =>
    .error (JsonError.mkCodec (.typeMismatch "object" other.kindName))

/-- Alias of `Json.field` matching `Lean.Json.getObjVal?` ergonomics. -/
@[inline] def getObjVal? (j : Json) (k : String) : Except JsonError Json :=
  j.field k

/-- Look up index `i` in a JSON array, returning `none` if out of bounds or not an array. -/
def at? (j : Json) (i : Nat) : Option Json :=
  match j with
  | .arr elems =>
    if h : i < elems.size then some elems[i] else none
  | _ => none

/-- Look up index `i` in a JSON array with structured `JsonError` on failure. -/
def atIdx (j : Json) (i : Nat) : Except JsonError Json :=
  match j with
  | .arr elems =>
    if h : i < elems.size then .ok elems[i]
    else .error (JsonError.mkCodec (.indexOutOfBounds i elems.size))
  | other =>
    .error (JsonError.mkCodec (.typeMismatch "array" other.kindName))

end Json

end LakeportJson
