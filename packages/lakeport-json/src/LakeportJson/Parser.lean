import LakeportJson.Types
import LakeportJson.Swar
/-!
# `LakeportJson.Parser` — High-Throughput RFC 8259 JSON Parser (SWAR + `ST` + 64-Slot Key Cache)

Strict RFC 8259 & I-JSON / Rust `serde_json` security-hardened compliance:
- C-runtime + SWAR UTF-8 validation (`Swar.validateUtf8`) with exact byte/line/col error attribution
- Full `\uXXXX` Unicode escapes & UTF-16 surrogate pair decoding (`\uD83D\uDE80` -> `U+1F680`)
- Strict rejection of lone surrogates, unescaped control bytes `< 0x20`, leading-zero numbers,
  huge scientific exponents (`> 20000`), trailing commas, and trailing non-whitespace bytes
- **Fast compiled path (`@[implemented_by]`)**:
  - Unboxed `USize` + `String.Internal.ugetUTF8Byte` SWAR string/whitespace/digit scanning
  - Single-allocation `String.extract` (`lean_string_utf8_extract_fast`) on unescaped strings
  - **64-slot direct-mapped object key cache** (`Array UInt32` + `Array String`, zero allocations on repeated keys!)
  - Persistent small-integer `Json` cache (`-16 .. 1023`) + unboxed 64-bit integer/decimal accumulator
  - `ST` world-erased value return (zero `Prod` or `Except` allocations per JSON value!)
  - Automatic fallback to iterative heap-stack `parseBytesCoreSpec` on `depth > 64` or cold error paths
    for `O(1)` C call-stack safety and bit-identical `(kind, offset, line, col)` diagnostics
-/

namespace LakeportJson

namespace Parser

/-- Default maximum container nesting depth (`1024`). -/
def defaultMaxDepth : Nat := 1024

@[inline] def parseHexDigit (b : UInt8) : Option Nat :=
  if 0x30 ≤ b && b ≤ 0x39 then
    some (b.toNat - 0x30)
  else if 0x61 ≤ b && b ≤ 0x66 then
    some (10 + (b.toNat - 0x61))
  else if 0x41 ≤ b && b ≤ 0x46 then
    some (10 + (b.toNat - 0x41))
  else
    none

/-- Parse 4 hex digits at `bs[pos .. pos + 4)` into `0 .. 0xFFFF`. -/
@[inline] def parseHex4 (bs : ByteArray) (pos : Nat) : Option Nat :=
  if pos + 4 > bs.size then
    none
  else
    match parseHexDigit ((byteAt bs pos)),
          parseHexDigit ((byteAt bs (pos + 1))),
          parseHexDigit ((byteAt bs (pos + 2))),
          parseHexDigit ((byteAt bs (pos + 3))) with
    | some d0, some d1, some d2, some d3 =>
      some ((d0 <<< 12) ||| (d1 <<< 8) ||| (d2 <<< 4) ||| d3)
    | _, _, _, _ => none

/-- Append a Unicode scalar value (`0 .. 0x10FFFF`, non-surrogate) as UTF-8 bytes. -/
@[inline] def pushCodepointUtf8 (out : ByteArray) (cp : Nat) : ByteArray :=
  if cp < 0x80 then
    out.push (UInt8.ofNat cp)
  else if cp < 0x800 then
    let b0 := UInt8.ofNat (0xC0 ||| (cp >>> 6))
    let b1 := UInt8.ofNat (0x80 ||| (cp &&& 0x3F))
    (out.push b0).push b1
  else if cp < 0x10000 then
    let b0 := UInt8.ofNat (0xE0 ||| (cp >>> 12))
    let b1 := UInt8.ofNat (0x80 ||| ((cp >>> 6) &&& 0x3F))
    let b2 := UInt8.ofNat (0x80 ||| (cp &&& 0x3F))
    ((out.push b0).push b1).push b2
  else
    let b0 := UInt8.ofNat (0xF0 ||| (cp >>> 18))
    let b1 := UInt8.ofNat (0x80 ||| ((cp >>> 12) &&& 0x3F))
    let b2 := UInt8.ofNat (0x80 ||| ((cp >>> 6) &&& 0x3F))
    let b3 := UInt8.ofNat (0x80 ||| (cp &&& 0x3F))
    (((out.push b0).push b1).push b2).push b3

def scanStringLoop (bs : ByteArray) (fuel pos total : Nat) (hasEsc : Bool) :
    Except (Nat × JsonErrorKind) (Bool × Nat) :=
  match fuel with
  | 0 => .error (total, .unexpectedEof)
  | fuel + 1 =>
    if pos ≥ total then
      .error (total, .unexpectedEof)
    else
      let runEnd := Swar.scanSafeStringRun bs pos total
      if runEnd ≥ total then
        .error (total, .unexpectedEof)
      else
        let b := (byteAt bs runEnd)
        if b == 0x22 then
          .ok (hasEsc, runEnd + 1)
        else if b < 0x20 then
          .error (runEnd, .unescapedControlChar)
        else
          let escStart := runEnd
          let p1 := runEnd + 1
          if p1 ≥ total then
            .error (total, .unexpectedEof)
          else
            let esc := (byteAt bs p1)
            if esc == 0x22 || esc == 0x5C || esc == 0x2F ||
                esc == 0x62 || esc == 0x66 || esc == 0x6E || esc == 0x72 || esc == 0x74 then
              scanStringLoop bs fuel (p1 + 1) total true
            else if esc == 0x75 then
              let p2 := p1 + 1
              match parseHex4 bs p2 with
              | none =>
                if p2 + 4 > total then .error (total, .unexpectedEof)
                else .error (escStart, .invalidUnicodeEscape)
              | some u1 =>
                let p3 := p2 + 4
                if 0xDC00 ≤ u1 && u1 ≤ 0xDFFF then
                  .error (escStart, .loneSurrogate)
                else if 0xD800 ≤ u1 && u1 ≤ 0xDBFF then
                  if p3 + 6 > total then
                    if p3 == total || (p3 + 1 == total && (byteAt bs p3) == 0x5C) then
                      .error (total, .unexpectedEof)
                    else
                      .error (escStart, .loneSurrogate)
                  else if (byteAt bs p3) != 0x5C || (byteAt bs (p3 + 1)) != 0x75 then
                    .error (escStart, .loneSurrogate)
                  else
                    match parseHex4 bs (p3 + 2) with
                    | none => .error (p3, .invalidUnicodeEscape)
                    | some u2 =>
                      if 0xDC00 ≤ u2 && u2 ≤ 0xDFFF then
                        scanStringLoop bs fuel (p3 + 6) total true
                      else
                        .error (escStart, .loneSurrogate)
                else
                  scanStringLoop bs fuel p3 total true
            else
              .error (escStart, .invalidEscape)

/--
Zero-allocation string scanner & validator starting at `quotePos` (`bs[quotePos] == '"'`).
Returns `(hasEscapes, nextPosAfterClosingQuote)` or `(errOffset, errKind)`.
-/
@[inline] def scanStringToken (bs : ByteArray) (quotePos : Nat) : Except (Nat × JsonErrorKind) (Bool × Nat) :=
  let total := bs.size
  scanStringLoop bs (total - quotePos + 1) (quotePos + 1) total false

def parseStringEscLoop (bs : ByteArray) (quotePos : Nat) (fuel pos total : Nat) (out : ByteArray) :
    Except (Nat × JsonErrorKind) (String × Nat) :=
  match fuel with
  | 0 => .error (total, .unexpectedEof)
  | fuel + 1 =>
    if pos ≥ total then
      .error (total, .unexpectedEof)
    else
      let runEnd := Swar.scanSafeStringRun bs pos total
      let o1 :=
        if runEnd > pos then ByteArray.copySlice bs pos out out.size (runEnd - pos) false
        else out
      if runEnd ≥ total then
        .error (total, .unexpectedEof)
      else
        let b := (byteAt bs runEnd)
        if b == 0x22 then
          match String.fromUTF8? o1 with
          | some s => .ok (s, runEnd + 1)
          | none => .error (quotePos, .invalidUtf8)
        else if b < 0x20 then
          .error (runEnd, .unescapedControlChar)
        else
          let escStart := runEnd
          let p1 := runEnd + 1
          if p1 ≥ total then
            .error (total, .unexpectedEof)
          else
            let esc := (byteAt bs p1)
            let p2 := p1 + 1
            if esc == 0x22 then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x22)
            else if esc == 0x5C then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x5C)
            else if esc == 0x2F then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x2F)
            else if esc == 0x62 then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x08)
            else if esc == 0x66 then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x0C)
            else if esc == 0x6E then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x0A)
            else if esc == 0x72 then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x0D)
            else if esc == 0x74 then parseStringEscLoop bs quotePos fuel p2 total (o1.push 0x09)
            else if esc == 0x75 then
              match parseHex4 bs p2 with
              | none =>
                if p2 + 4 > total then .error (total, .unexpectedEof)
                else .error (escStart, .invalidUnicodeEscape)
              | some u1 =>
                let p3 := p2 + 4
                if 0xDC00 ≤ u1 && u1 ≤ 0xDFFF then
                  .error (escStart, .loneSurrogate)
                else if 0xD800 ≤ u1 && u1 ≤ 0xDBFF then
                  if p3 + 6 > total then
                    if p3 == total || (p3 + 1 == total && (byteAt bs p3) == 0x5C) then
                      .error (total, .unexpectedEof)
                    else
                      .error (escStart, .loneSurrogate)
                  else if (byteAt bs p3) != 0x5C || (byteAt bs (p3 + 1)) != 0x75 then
                    .error (escStart, .loneSurrogate)
                  else
                    match parseHex4 bs (p3 + 2) with
                    | none => .error (p3, .invalidUnicodeEscape)
                    | some u2 =>
                      if 0xDC00 ≤ u2 && u2 ≤ 0xDFFF then
                        let scalar := 0x10000 + ((u1 - 0xD800) <<< 10) + (u2 - 0xDC00)
                        parseStringEscLoop bs quotePos fuel (p3 + 6) total (pushCodepointUtf8 o1 scalar)
                      else
                        .error (escStart, .loneSurrogate)
                else
                  parseStringEscLoop bs quotePos fuel p3 total (pushCodepointUtf8 o1 u1)
            else
              .error (escStart, .invalidEscape)

/--
Parse and decode a JSON string starting at `quotePos` (`bs[quotePos] == '"'`), assuming `bs`
has already been validated as strict UTF-8.
-/
def parseStringAt (bs : ByteArray) (quotePos : Nat) : Except (Nat × JsonErrorKind) (String × Nat) :=
  let total := bs.size
  let firstEnd := Swar.scanSafeStringRun bs (quotePos + 1) total
  if firstEnd ≥ total then
    .error (total, .unexpectedEof)
  else
    let stopByte := (byteAt bs firstEnd)
    if stopByte == 0x22 then
      let slice := bs.extract (quotePos + 1) firstEnd
      match String.fromUTF8? slice with
      | some s => .ok (s, firstEnd + 1)
      | none => .error (quotePos + 1, .invalidUtf8)
    else if stopByte < 0x20 then
      .error (firstEnd, .unescapedControlChar)
    else
      let prefixLen := firstEnd - (quotePos + 1)
      let out0 := ByteArray.emptyWithCapacity (prefixLen + 32)
      let out1 := if prefixLen > 0 then ByteArray.copySlice bs (quotePos + 1) out0 0 prefixLen false else out0
      parseStringEscLoop bs quotePos (total - firstEnd + 1) firstEnd total out1

/-- Container frame on the explicit heap stack (eliminates recursion on JSON nesting depth). -/
inductive ContainerFrame where
  | arr (elems : Array Json)
  | objWaitKey (fields : Array (String × Json))
  | objWaitVal (fields : Array (String × Json)) (key : String)
  deriving Inhabited

inductive ParseMode where
  | expectValue (allowCloseArr : Bool)
  | expectObjKey (allowCloseObj : Bool)
  | afterValue

@[inline] def deliverCompletedValue (stack : Array ContainerFrame) (val : Json) :
    Option Json × Array ContainerFrame :=
  if stack.size == 0 then
    (some val, stack)
  else
    let top := (stack.getD (stack.size - 1) default)
    let stack0 := stack.pop
    match top with
    | .arr elems =>
      (none, stack0.push (.arr (elems.push val)))
    | .objWaitVal fields key =>
      (none, stack0.push (.objWaitKey (fields.push (key, val))))
    | .objWaitKey fields =>
      (none, stack0.push (.objWaitKey fields))

@[inline] def finishOrContinue (bs : ByteArray) (pos total : Nat) (rootVal? : Option Json) :
    Option (Except JsonError Json) :=
  match rootVal? with
  | none => none
  | some rootVal =>
    let trail := Swar.skipWhitespace bs pos total
    if trail == total then some (.ok rootVal)
    else some (.error (JsonError.atOffset bs trail .trailingBytes))

def parseMainLoop (bs : ByteArray) (maxDepth total : Nat) (fuel pos : Nat)
    (mode : ParseMode) (stack : Array ContainerFrame) : Except JsonError Json :=
  match fuel with
  | 0 => .error (JsonError.atOffset bs total .unexpectedEof)
  | fuel + 1 =>
    match mode with
    | .expectValue allowCloseArr =>
      let pos := Swar.skipWhitespace bs pos total
      if pos ≥ total then
        .error (JsonError.atOffset bs total .unexpectedEof)
      else
        let b := (byteAt bs pos)
        if b == 0x5D then
          if allowCloseArr && stack.size > 0 then
            let nextPos := pos + 1
            let popped := stack.pop
            let (done?, stack') := deliverCompletedValue popped (.arr #[])
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
          else
            .error (JsonError.atOffset bs pos .unexpectedToken)
        else if b == 0x5B then
          if stack.size ≥ maxDepth then
            .error (JsonError.atOffset bs pos .maxDepthExceeded)
          else
            parseMainLoop bs maxDepth total fuel (pos + 1) (.expectValue true) (stack.push (.arr #[]))
        else if b == 0x7B then
          if stack.size ≥ maxDepth then
            .error (JsonError.atOffset bs pos .maxDepthExceeded)
          else
            parseMainLoop bs maxDepth total fuel (pos + 1) (.expectObjKey true) (stack.push (.objWaitKey #[]))
        else if b == 0x22 then
          match parseStringAt bs pos with
          | .error (off, k) => .error (JsonError.atOffset bs off k)
          | .ok (s, nextPos) =>
            let (done?, stack') := deliverCompletedValue stack (.str s)
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
        else if b == 0x6E then
          if pos + 4 ≤ total && (byteAt bs (pos + 1)) == 0x75 &&
              (byteAt bs (pos + 2)) == 0x6C && (byteAt bs (pos + 3)) == 0x6C then
            let nextPos := pos + 4
            let (done?, stack') := deliverCompletedValue stack .null
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
          else
            let errOff := if pos + 4 > total then total else pos
            let errKind := if pos + 4 > total && (
                (pos + 1 == total) ||
                (pos + 2 == total && (byteAt bs (pos + 1)) == 0x75) ||
                (pos + 3 == total && (byteAt bs (pos + 1)) == 0x75 && (byteAt bs (pos + 2)) == 0x6C)
              ) then JsonErrorKind.unexpectedEof else .unexpectedToken
            .error (JsonError.atOffset bs errOff errKind)
        else if b == 0x74 then
          if pos + 4 ≤ total && (byteAt bs (pos + 1)) == 0x72 &&
              (byteAt bs (pos + 2)) == 0x75 && (byteAt bs (pos + 3)) == 0x65 then
            let nextPos := pos + 4
            let (done?, stack') := deliverCompletedValue stack (.bool true)
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
          else
            let errOff := if pos + 4 > total then total else pos
            let errKind := if pos + 4 > total && (
                (pos + 1 == total) ||
                (pos + 2 == total && (byteAt bs (pos + 1)) == 0x72) ||
                (pos + 3 == total && (byteAt bs (pos + 1)) == 0x72 && (byteAt bs (pos + 2)) == 0x75)
              ) then JsonErrorKind.unexpectedEof else .unexpectedToken
            .error (JsonError.atOffset bs errOff errKind)
        else if b == 0x66 then
          if pos + 5 ≤ total && (byteAt bs (pos + 1)) == 0x61 &&
              (byteAt bs (pos + 2)) == 0x6C && (byteAt bs (pos + 3)) == 0x73 &&
              (byteAt bs (pos + 4)) == 0x65 then
            let nextPos := pos + 5
            let (done?, stack') := deliverCompletedValue stack (.bool false)
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
          else
            let errOff := if pos + 5 > total then total else pos
            let errKind := if pos + 5 > total && (
                (pos + 1 == total) ||
                (pos + 2 == total && (byteAt bs (pos + 1)) == 0x61) ||
                (pos + 3 == total && (byteAt bs (pos + 1)) == 0x61 && (byteAt bs (pos + 2)) == 0x6C) ||
                (pos + 4 == total && (byteAt bs (pos + 1)) == 0x61 && (byteAt bs (pos + 2)) == 0x6C && (byteAt bs (pos + 3)) == 0x73)
              ) then JsonErrorKind.unexpectedEof else .unexpectedToken
            .error (JsonError.atOffset bs errOff errKind)
        else if b == 0x2D || isDigitByte b then
          match scanJsonNumberBytes bs pos total with
          | .error (off, k) => .error (JsonError.atOffset bs off k)
          | .ok (num, nextPos) =>
            let (done?, stack') := deliverCompletedValue stack (.num num)
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
        else
          .error (JsonError.atOffset bs pos .unexpectedToken)

    | .expectObjKey allowCloseObj =>
      let pos := Swar.skipWhitespace bs pos total
      if pos ≥ total then
        .error (JsonError.atOffset bs total .unexpectedEof)
      else
        let b := (byteAt bs pos)
        if b == 0x7D then
          if allowCloseObj && stack.size > 0 then
            let top := (stack.getD (stack.size - 1) default)
            let popped := stack.pop
            match top with
            | .objWaitKey fields =>
              let nextPos := pos + 1
              let (done?, stack') := deliverCompletedValue popped (.obj fields)
              match finishOrContinue bs nextPos total done? with
              | some res => res
              | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
            | _ => .error (JsonError.atOffset bs pos .unexpectedToken)
          else
            .error (JsonError.atOffset bs pos .unexpectedToken)
        else if b == 0x22 then
          match parseStringAt bs pos with
          | .error (off, k) => .error (JsonError.atOffset bs off k)
          | .ok (key, afterKey) =>
            let colonPos := Swar.skipWhitespace bs afterKey total
            if colonPos ≥ total then
              .error (JsonError.atOffset bs total .unexpectedEof)
            else if (byteAt bs colonPos) != 0x3A then
              .error (JsonError.atOffset bs colonPos .unexpectedToken)
            else
              let top := (stack.getD (stack.size - 1) default)
              let stack0 := stack.pop
              match top with
              | .objWaitKey fields =>
                let stack' := stack0.push (.objWaitVal fields key)
                parseMainLoop bs maxDepth total fuel (colonPos + 1) (.expectValue false) stack'
              | _ => .error (JsonError.atOffset bs pos .unexpectedToken)
        else
          .error (JsonError.atOffset bs pos .unexpectedToken)

    | .afterValue =>
      let pos := Swar.skipWhitespace bs pos total
      if pos ≥ total then
        .error (JsonError.atOffset bs total .unexpectedEof)
      else
        let b := (byteAt bs pos)
        let top := (stack.getD (stack.size - 1) default)
        let popped := stack.pop
        match top with
        | .arr elems =>
          if b == 0x2C then
            parseMainLoop bs maxDepth total fuel (pos + 1) (.expectValue false) (popped.push (.arr elems))
          else if b == 0x5D then
            let nextPos := pos + 1
            let (done?, stack') := deliverCompletedValue popped (.arr elems)
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
          else
            .error (JsonError.atOffset bs pos .unexpectedToken)
        | .objWaitKey fields =>
          if b == 0x2C then
            parseMainLoop bs maxDepth total fuel (pos + 1) (.expectObjKey false) (popped.push (.objWaitKey fields))
          else if b == 0x7D then
            let nextPos := pos + 1
            let (done?, stack') := deliverCompletedValue popped (.obj fields)
            match finishOrContinue bs nextPos total done? with
            | some res => res
            | none => parseMainLoop bs maxDepth total fuel nextPos .afterValue stack'
          else
            .error (JsonError.atOffset bs pos .unexpectedToken)
        | .objWaitVal _ _ =>
          .error (JsonError.atOffset bs pos .unexpectedToken)

/-- Kernel-reducible reference specification for `parseBytesCore`. -/
def parseBytesCoreSpec (bs : ByteArray) (maxDepth : Nat := defaultMaxDepth) (skipUtf8Check : Bool := false) :
    Except JsonError Json :=
  if !skipUtf8Check then
    match Swar.validateUtf8Slice bs 0 bs.size with
    | some badOff => .error (JsonError.atOffset bs badOff .invalidUtf8)
    | none => parseMainLoop bs maxDepth bs.size (bs.size + 2) 0 (.expectValue false) #[]
  else
    parseMainLoop bs maxDepth bs.size (bs.size + 2) 0 (.expectValue false) #[]

/-! ## High-Throughput `ST` + 64-Slot KeyCache + `lean_string_utf8_extract_fast` Fast Path -/

namespace FastDom

def jNull     : Json := .null
def jTrue     : Json := .bool true
def jFalse    : Json := .bool false
def jZero     : Json := .num JsonNumber.zero
def jEmptyArr : Json := .arr #[]
def jEmptyObj : Json := .obj #[]

/-- Persistent pre-allocated `Json.num` values for integers `-16 .. 1023`. -/
def smallNumVals : Array Json := Id.run do
  let mut a := Array.mkEmpty 1040
  for k in [0:1040] do
    a := a.push (.num { mantissa := Int.ofNat k - 16, exponent := 0 })
  return a

@[inline] def mkFastIntJson (neg : Bool) (u : UInt64) : Json :=
  if !neg && u < 1024 then (smallNumVals.getD ((u + 16).toNat) default)
  else if neg && u ≤ 16 then (smallNumVals.getD ((16 - u).toNat) default)
  else .num { mantissa := if neg then -(Int.ofNat u.toNat) else Int.ofNat u.toNat, exponent := 0 }

/-- `0xFFFFFFFF` constructed via shifts (`< 2^16` literals for 32-bit `wasm32` C codegen). -/
@[inline] def sentinel32 : UInt32 :=
  ((0xFFFF : UInt32) <<< 16) ||| 0xFFFF

/-- Max buffer size (`1 GiB`) eligible for 32-bit unboxed position ref (`< sentinel32` on both 32/64-bit). -/
@[inline] def maxFastInputBytes : Nat :=
  1 <<< 30

def initKcMeta : Array UInt32 := Array.replicate 128 sentinel32
def initKcStrs : Array String := Array.replicate 64 ""

structure ParseCtx (σ : Type) where
  rPos   : ST.Ref σ UInt32
  kcMeta : ST.Ref σ (Array UInt32)
  kcStrs : ST.Ref σ (Array String)

def eqBytesStr (s : @& String) (lim a b rem : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : Bool :=
  if _hr : rem == 0 then true
  else if ha : a < lim then
    if hb : b < lim then
      if Swar.ugetS s lim a hLim ha == Swar.ugetS s lim b hLim hb then
        eqBytesStr s lim (a + 1) (b + 1) (rem - 1) hLim
      else false
    else false
  else false
termination_by rem.toNat
decreasing_by exact Swar.usize_pred_lt _hr

@[inline] def fastExtractClean (s : @& String) (lim bOff eOff : USize)
    (hLim : lim.toNat ≤ s.utf8ByteSize) (he : eOff < lim) : String :=
  if hbLt : bOff < eOff then
    have hbLim : bOff < lim := by
      have := USize.lt_iff_toNat_lt.mp hbLt
      have := USize.lt_iff_toNat_lt.mp he
      exact USize.lt_iff_toNat_lt.mpr (by omega)
    have hlt1 : (⟨bOff.toNat⟩ : String.Pos.Raw) < s.rawEndPos := by
      simp [String.Pos.Raw.lt_iff]; have := USize.lt_iff_toNat_lt.mp hbLim; omega
    have hlt2 : (⟨eOff.toNat⟩ : String.Pos.Raw) < s.rawEndPos := by
      simp [String.Pos.Raw.lt_iff]; have := USize.lt_iff_toNat_lt.mp he; omega
    let b1 : UInt8 := s.getUTF8Byte ⟨bOff.toNat⟩ hlt1
    let b2 : UInt8 := s.getUTF8Byte ⟨eOff.toNat⟩ hlt2
    if h1 : b1.IsUTF8FirstByte then
      if h2 : b2.IsUTF8FirstByte then
        have hv1 : (⟨bOff.toNat⟩ : String.Pos.Raw).IsValid s :=
          String.Pos.Raw.isValid_iff_isUTF8FirstByte.mpr (Or.inr ⟨hlt1, h1⟩)
        have hv2 : (⟨eOff.toNat⟩ : String.Pos.Raw).IsValid s :=
          String.Pos.Raw.isValid_iff_isUTF8FirstByte.mpr (Or.inr ⟨hlt2, h2⟩)
        s.extract ⟨⟨bOff.toNat⟩, hv1⟩ ⟨⟨eOff.toNat⟩, hv2⟩
      else String.Internal.extract s ⟨bOff.toNat⟩ ⟨eOff.toNat⟩
    else String.Internal.extract s ⟨bOff.toNat⟩ ⟨eOff.toNat⟩
  else ""

@[inline] def hexDigitU (b : UInt8) : UInt32 :=
  if b - 0x30 < 10 then (b - 0x30).toUInt32
  else if b - 0x61 < 6 then (b - 0x61 + 10).toUInt32
  else if b - 0x41 < 6 then (b - 0x41 + 10).toUInt32
  else sentinel32

@[inline] def readHex4Str (s : @& String) (lim p0 : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : UInt32 :=
  if hp0 : p0 < lim then
    let p1 := p0 + 1
    if hp1 : p1 < lim then
      let p2 := p1 + 1
      if hp2 : p2 < lim then
        let p3 := p2 + 1
        if hp3 : p3 < lim then
          let d0 := hexDigitU (Swar.ugetS s lim p0 hLim hp0)
          let d1 := hexDigitU (Swar.ugetS s lim p1 hLim hp1)
          let d2 := hexDigitU (Swar.ugetS s lim p2 hLim hp2)
          let d3 := hexDigitU (Swar.ugetS s lim p3 hLim hp3)
          if d0 < 16 && d1 < 16 && d2 < 16 && d3 < 16 then
            (d0 <<< 12) ||| (d1 <<< 8) ||| (d2 <<< 4) ||| d3
          else sentinel32
        else sentinel32
      else sentinel32
    else sentinel32
  else sentinel32

def decodeEscStrLoop (s : @& String) (lim fuel pos : USize) (acc : String)
    (hLim : lim.toNat ≤ s.utf8ByteSize) : String × USize :=
  if _hf : fuel == 0 then ("", 0)
  else
    let runEnd := Swar.scanSafeRunStr s lim pos hLim
    if he : runEnd < lim then
      let acc1 := if pos < runEnd then acc.append (fastExtractClean s lim pos runEnd hLim he) else acc
      let b := Swar.ugetS s lim runEnd hLim he
      if b == 0x22 then (acc1, runEnd + 1)
      else if b == 0x5C then
        let p1 := runEnd + 1
        if hp1 : p1 < lim then
          let esc := Swar.ugetS s lim p1 hLim hp1
          let p2 := p1 + 1
          if esc == 0x22 then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '"') hLim
          else if esc == 0x5C then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '\\') hLim
          else if esc == 0x2F then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '/') hLim
          else if esc == 0x6E then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '\n') hLim
          else if esc == 0x72 then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '\r') hLim
          else if esc == 0x74 then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '\t') hLim
          else if esc == 0x62 then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '\x08') hLim
          else if esc == 0x66 then decodeEscStrLoop s lim (fuel - 1) p2 (acc1.push '\x0C') hLim
          else if esc == 0x75 then
            let u1 := readHex4Str s lim p2 hLim
            if u1 == sentinel32 then ("", 0)
            else
              let p3 := p2 + 4
              if 0xDC00 ≤ u1 && u1 ≤ 0xDFFF then
                ("", 0)
              else if 0xD800 ≤ u1 && u1 ≤ 0xDBFF then
                if hp3 : p3 < lim then
                  let p4 := p3 + 1
                  if hp4 : p4 < lim then
                    if Swar.ugetS s lim p3 hLim hp3 == 0x5C && Swar.ugetS s lim p4 hLim hp4 == 0x75 then
                      let u2 := readHex4Str s lim (p4 + 1) hLim
                      if 0xDC00 ≤ u2 && u2 ≤ 0xDFFF then
                        let scalar := 0x10000 + (((u1 - 0xD800).toNat) <<< 10) + (u2 - 0xDC00).toNat
                        decodeEscStrLoop s lim (fuel - 1) (p4 + 5) (acc1.push (Char.ofNat scalar)) hLim
                      else ("", 0)
                    else ("", 0)
                  else ("", 0)
                else ("", 0)
              else
                decodeEscStrLoop s lim (fuel - 1) p3 (acc1.push (Char.ofNat u1.toNat)) hLim
          else ("", 0)
        else ("", 0)
      else ("", 0)
    else ("", 0)
termination_by fuel.toNat
decreasing_by all_goals exact Swar.usize_pred_lt _hf

@[inline] def parseStrST (s : @& String) (lim p : USize) (ctx : @& ParseCtx σ)
    (hLim : lim.toNat ≤ s.utf8ByteSize) : ST σ String := do
  let bOff := p + 1
  let eOff := Swar.scanSafeRunStr s lim bOff hLim
  if he : eOff < lim then
    let stopB := Swar.ugetS s lim eOff hLim he
    if stopB == 0x22 then
      ctx.rPos.set (eOff + 1).toUInt32
      pure (fastExtractClean s lim bOff eOff hLim he)
    else if stopB == 0x5C then
      let pfx := fastExtractClean s lim bOff eOff hLim he
      let (res, nxt) := decodeEscStrLoop s lim (lim + 2) eOff pfx hLim
      if nxt == 0 then ctx.rPos.set sentinel32; pure ""
      else ctx.rPos.set nxt.toUInt32; pure res
    else
      ctx.rPos.set sentinel32
      pure ""
  else
    ctx.rPos.set sentinel32
    pure ""

@[inline] def parseKeyCachedST (s : @& String) (lim p : USize) (ctx : @& ParseCtx σ)
    (hLim : lim.toNat ≤ s.utf8ByteSize) : ST σ String := do
  let kStart := p + 1
  let kEnd := Swar.scanSafeRunStr s lim kStart hLim
  if he : kEnd < lim then
    let stopB := Swar.ugetS s lim kEnd hLim he
    if stopB == 0x22 then
      ctx.rPos.set (kEnd + 1).toUInt32
      let kLen := kEnd - kStart
      if hkPos : kStart < kEnd then
        if kLen < 64 then
          have hkLim : kStart < lim := by
            have := USize.lt_iff_toNat_lt.mp hkPos
            have := USize.lt_iff_toNat_lt.mp he
            exact USize.lt_iff_toNat_lt.mpr (by omega)
          let kLast := kEnd - 1
          if hkLastLim : kLast < lim then
            let b0 := Swar.ugetS s lim kStart hLim hkLim
            let bL := Swar.ugetS s lim kLast hLim hkLastLim
            let slot := ((b0.toUSize * 131 + bL.toUSize * 17 + kLen) &&& 63).toNat
            let metaArr ← ctx.kcMeta.get
            let cLen := (metaArr.getD (slot * 2 + 1) default)
            if cLen == kLen.toUInt32 then
              let cOff := (metaArr.getD (slot * 2) default).toUSize
              if eqBytesStr s lim cOff kStart kLen hLim then
                let strsArr ← ctx.kcStrs.get
                return (strsArr.getD (slot) default)
            let str := fastExtractClean s lim kStart kEnd hLim he
            let ks32 := kStart.toUInt32
            let kl32 := kLen.toUInt32
            ctx.kcMeta.modify fun m0 => (m0.setIfInBounds (slot * 2) ks32).setIfInBounds (slot * 2 + 1) kl32
            ctx.kcStrs.modify fun s0 => s0.setIfInBounds slot str
            return str
          else
            return fastExtractClean s lim kStart kEnd hLim he
        else
          return fastExtractClean s lim kStart kEnd hLim he
      else
        return ""
    else if stopB == 0x5C then
      let pfx := fastExtractClean s lim kStart kEnd hLim he
      let (res, nxt) := decodeEscStrLoop s lim (lim + 2) kEnd pfx hLim
      if nxt == 0 then ctx.rPos.set sentinel32; return ""
      else ctx.rPos.set nxt.toUInt32; return res
    else
      ctx.rPos.set sentinel32
      return ""
  else
    ctx.rPos.set sentinel32
    return ""

/-- Cold-path arbitrary-precision / scientific-notation number fallback on `s.toByteArray`. -/
@[noinline] def parseBigOrSciNumST (s : @& String) (pos : USize) (ctx : @& ParseCtx σ) : ST σ Json := do
  let bs := s.toByteArray
  match scanJsonNumberBytes bs pos.toNat bs.size with
  | .ok (num, nextPos) =>
    ctx.rPos.set nextPos.toUInt32
    return .num num
  | .error _ =>
    ctx.rPos.set sentinel32
    return jNull

@[inline] def parseNumST (s : @& String) (lim pos : USize) (b0 : UInt8) (ctx : @& ParseCtx σ)
    (hLim : lim.toNat ≤ s.utf8ByteSize) : ST σ Json := do
  let neg := b0 == 0x2D
  let np0 := if neg then pos + 1 else pos
  if hnp0 : np0 < lim then
    let d0 := Swar.ugetS s lim np0 hLim hnp0
    if d0 == 0x30 then
      let p1 := np0 + 1
      if hp1 : p1 < lim then
        let nb := Swar.ugetS s lim p1 hLim hp1
        if nb - 0x30 < 10 then
          ctx.rPos.set sentinel32; return jNull
        else if nb == 0x2E || nb == 0x65 || nb == 0x45 then
          parseBigOrSciNumST s pos ctx
        else
          ctx.rPos.set p1.toUInt32; return jZero
      else
        ctx.rPos.set p1.toUInt32; return jZero
    else if d0 - 0x30 < 10 then
      let pIntEnd := Swar.skipDigitsStr s lim (np0 + 1) hLim
      let intDigits := pIntEnd - np0
      if hpDot : pIntEnd < lim then
        let nb := Swar.ugetS s lim pIntEnd hLim hpDot
        if nb == 0x2E then
          let fStart := pIntEnd + 1
          if hf0 : fStart < lim then
            let fd0 := Swar.ugetS s lim fStart hLim hf0
            if fd0 - 0x30 < 10 then
              let pFracEnd := Swar.skipDigitsStr s lim (fStart + 1) hLim
              let fracDigits := pFracEnd - fStart
              let hasExp :=
                if hpe : pFracEnd < lim then
                  let eb := Swar.ugetS s lim pFracEnd hLim hpe
                  eb == 0x65 || eb == 0x45
                else false
              if !hasExp && intDigits + fracDigits ≤ 18 then
                if hStop1 : pIntEnd ≤ lim then
                  if hStop2 : pFracEnd ≤ lim then
                    have hs1 : pIntEnd.toNat ≤ s.utf8ByteSize := by have := USize.le_iff_toNat_le.mp hStop1; omega
                    have hs2 : pFracEnd.toNat ≤ s.utf8ByteSize := by have := USize.le_iff_toNat_le.mp hStop2; omega
                    let uInt := Swar.accumDigitsU64Str s pIntEnd (np0 + 1) (d0 - 0x30).toUInt64 hs1
                    let uFull := Swar.accumDigitsU64Str s pFracEnd (fStart + 1) (uInt * 10 + (fd0 - 0x30).toUInt64) hs2
                    let mant : Int := if neg then -(Int.ofNat uFull.toNat) else Int.ofNat uFull.toNat
                    ctx.rPos.set pFracEnd.toUInt32
                    return .num { mantissa := mant, exponent := fracDigits.toNat }
                  else parseBigOrSciNumST s pos ctx
                else parseBigOrSciNumST s pos ctx
              else
                parseBigOrSciNumST s pos ctx
            else
              ctx.rPos.set sentinel32; return jNull
          else
            ctx.rPos.set sentinel32; return jNull
        else if nb == 0x65 || nb == 0x45 then
          parseBigOrSciNumST s pos ctx
        else if intDigits ≤ 18 then
          have hs1 : pIntEnd.toNat ≤ s.utf8ByteSize := by have := USize.lt_iff_toNat_lt.mp hpDot; omega
          let uInt := Swar.accumDigitsU64Str s pIntEnd (np0 + 1) (d0 - 0x30).toUInt64 hs1
          ctx.rPos.set pIntEnd.toUInt32
          return mkFastIntJson neg uInt
        else
          parseBigOrSciNumST s pos ctx
      else
        if intDigits ≤ 18 then
          if hStop1 : pIntEnd ≤ lim then
            have hs1 : pIntEnd.toNat ≤ s.utf8ByteSize := by have := USize.le_iff_toNat_le.mp hStop1; omega
            let uInt := Swar.accumDigitsU64Str s pIntEnd (np0 + 1) (d0 - 0x30).toUInt64 hs1
            ctx.rPos.set pIntEnd.toUInt32
            return mkFastIntJson neg uInt
          else parseBigOrSciNumST s pos ctx
        else
          parseBigOrSciNumST s pos ctx
    else
      ctx.rPos.set sentinel32; return jNull
  else
    ctx.rPos.set sentinel32; return jNull

@[inline] def matchLitTrue (s : @& String) (lim pos : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : Bool :=
  let p1 := pos + 1
  if hp1 : p1 < lim then
    let p2 := p1 + 1
    if hp2 : p2 < lim then
      let p3 := p2 + 1
      if hp3 : p3 < lim then
        Swar.ugetS s lim p1 hLim hp1 == 0x72 &&
        Swar.ugetS s lim p2 hLim hp2 == 0x75 &&
        Swar.ugetS s lim p3 hLim hp3 == 0x65
      else false
    else false
  else false

@[inline] def matchLitNull (s : @& String) (lim pos : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : Bool :=
  let p1 := pos + 1
  if hp1 : p1 < lim then
    let p2 := p1 + 1
    if hp2 : p2 < lim then
      let p3 := p2 + 1
      if hp3 : p3 < lim then
        Swar.ugetS s lim p1 hLim hp1 == 0x75 &&
        Swar.ugetS s lim p2 hLim hp2 == 0x6C &&
        Swar.ugetS s lim p3 hLim hp3 == 0x6C
      else false
    else false
  else false

@[inline] def matchLitFalse (s : @& String) (lim pos : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : Bool :=
  let p1 := pos + 1
  if hp1 : p1 < lim then
    let p2 := p1 + 1
    if hp2 : p2 < lim then
      let p3 := p2 + 1
      if hp3 : p3 < lim then
        let p4 := p3 + 1
        if hp4 : p4 < lim then
          Swar.ugetS s lim p1 hLim hp1 == 0x61 &&
          Swar.ugetS s lim p2 hLim hp2 == 0x6C &&
          Swar.ugetS s lim p3 hLim hp3 == 0x73 &&
          Swar.ugetS s lim p4 hLim hp4 == 0x65
        else false
      else false
    else false
  else false

mutual
def parseValST (s : @& String) (lim : USize) (depth : Nat) (ctx : @& ParseCtx σ)
    (hLim : lim.toNat ≤ s.utf8ByteSize) : ST σ Json := do
  match depth with
  | 0 => ctx.rPos.set sentinel32; return jNull
  | depth + 1 =>
    let p0 ← ctx.rPos.get
    let pos := Swar.skipWsFastStr s lim p0.toUSize hLim
    if hp : pos < lim then
      let b := Swar.ugetS s lim pos hLim hp
      if b == 0x22 then
        let str ← parseStrST s lim pos ctx hLim
        return .str str
      else if b == 0x7B then
        if depth == 0 then
          ctx.rPos.set sentinel32; return jNull
        else
          let p1 := Swar.skipWsFastStr s lim (pos + 1) hLim
          if hp1 : p1 < lim then
            if Swar.ugetS s lim p1 hLim hp1 == 0x7D then
              ctx.rPos.set (p1 + 1).toUInt32
              return jEmptyObj
            else
              ctx.rPos.set p1.toUInt32
              parseObjST s lim depth lim (Array.mkEmpty 8) ctx hLim
          else
            ctx.rPos.set sentinel32; return jNull
      else if b == 0x5B then
        if depth == 0 then
          ctx.rPos.set sentinel32; return jNull
        else
          let p1 := Swar.skipWsFastStr s lim (pos + 1) hLim
          if hp1 : p1 < lim then
            if Swar.ugetS s lim p1 hLim hp1 == 0x5D then
              ctx.rPos.set (p1 + 1).toUInt32
              return jEmptyArr
            else
              ctx.rPos.set p1.toUInt32
              parseArrST s lim depth lim (Array.mkEmpty 8) ctx hLim
          else
            ctx.rPos.set sentinel32; return jNull
      else if b == 0x74 then
        if matchLitTrue s lim pos hLim then
          ctx.rPos.set (pos + 4).toUInt32; return jTrue
        else
          ctx.rPos.set sentinel32; return jNull
      else if b == 0x66 then
        if matchLitFalse s lim pos hLim then
          ctx.rPos.set (pos + 5).toUInt32; return jFalse
        else
          ctx.rPos.set sentinel32; return jNull
      else if b == 0x6E then
        if matchLitNull s lim pos hLim then
          ctx.rPos.set (pos + 4).toUInt32; return jNull
        else
          ctx.rPos.set sentinel32; return jNull
      else if b == 0x2D || b - 0x30 < 10 then
        parseNumST s lim pos b ctx hLim
      else
        ctx.rPos.set sentinel32; return jNull
    else
      ctx.rPos.set sentinel32; return jNull
termination_by (depth, 0)
decreasing_by all_goals simp_wf; exact Prod.Lex.left _ _ (Nat.lt_succ_self _)

def parseArrST (s : @& String) (lim : USize) (depth : Nat) (fuel : USize)
    (elems : Array Json) (ctx : @& ParseCtx σ) (hLim : lim.toNat ≤ s.utf8ByteSize) : ST σ Json := do
  if _hf : fuel == 0 then ctx.rPos.set sentinel32; return jNull
  else
    let v ← parseValST s lim depth ctx hLim
    let afterVal ← ctx.rPos.get
    if afterVal == sentinel32 then return jNull
    else
      let elems' := elems.push v
      let sepPos := Swar.skipWsFastStr s lim afterVal.toUSize hLim
      if hs : sepPos < lim then
        let sb := Swar.ugetS s lim sepPos hLim hs
        if sb == 0x2C then
          ctx.rPos.set (sepPos + 1).toUInt32
          parseArrST s lim depth (fuel - 1) elems' ctx hLim
        else if sb == 0x5D then
          ctx.rPos.set (sepPos + 1).toUInt32
          return .arr elems'
        else ctx.rPos.set sentinel32; return jNull
      else ctx.rPos.set sentinel32; return jNull
termination_by (depth, fuel.toNat + 1)
decreasing_by
  all_goals simp_wf
  · exact Prod.Lex.right _ (Nat.zero_lt_succ _)
  · exact Prod.Lex.right _ (Nat.succ_lt_succ (Swar.usize_pred_lt _hf))

def parseObjST (s : @& String) (lim : USize) (depth : Nat) (fuel : USize)
    (fields : Array (String × Json)) (ctx : @& ParseCtx σ) (hLim : lim.toNat ≤ s.utf8ByteSize) : ST σ Json := do
  if _hf : fuel == 0 then ctx.rPos.set sentinel32; return jNull
  else
    let p0 ← ctx.rPos.get
    let pos := Swar.skipWsFastStr s lim p0.toUSize hLim
    if hp : pos < lim then
      if Swar.ugetS s lim pos hLim hp == 0x22 then
        let k ← parseKeyCachedST s lim pos ctx hLim
        let afterKey ← ctx.rPos.get
        if afterKey == sentinel32 then return jNull
        else
          let colonPos := Swar.skipWsFastStr s lim afterKey.toUSize hLim
          if hc : colonPos < lim then
            if Swar.ugetS s lim colonPos hLim hc == 0x3A then
              ctx.rPos.set (colonPos + 1).toUInt32
              let v ← parseValST s lim depth ctx hLim
              let afterVal ← ctx.rPos.get
              if afterVal == sentinel32 then return jNull
              else
                let fields' := fields.push (k, v)
                let sepPos := Swar.skipWsFastStr s lim afterVal.toUSize hLim
                if hs : sepPos < lim then
                  let sb := Swar.ugetS s lim sepPos hLim hs
                  if sb == 0x2C then
                    ctx.rPos.set (sepPos + 1).toUInt32
                    parseObjST s lim depth (fuel - 1) fields' ctx hLim
                  else if sb == 0x7D then
                    ctx.rPos.set (sepPos + 1).toUInt32
                    return .obj fields'
                  else ctx.rPos.set sentinel32; return jNull
                else ctx.rPos.set sentinel32; return jNull
            else ctx.rPos.set sentinel32; return jNull
          else ctx.rPos.set sentinel32; return jNull
      else ctx.rPos.set sentinel32; return jNull
    else ctx.rPos.set sentinel32; return jNull
termination_by (depth, fuel.toNat + 1)
decreasing_by
  all_goals simp_wf
  · exact Prod.Lex.right _ (Nat.zero_lt_succ _)
  · exact Prod.Lex.right _ (Nat.succ_lt_succ (Swar.usize_pred_lt _hf))
end

@[inline] def tryParseStringFast (s : @& String) (maxDepth : Nat) : Option Json :=
  let sz := s.utf8ByteSize
  if sz == 0 || sz ≥ maxFastInputBytes then
    none
  else if _hFit : sz < USize.size then
    let lim : USize := USize.ofNat sz
    have hLim : lim.toNat ≤ sz := USize.toNat_ofNat_le
    let depthBudget := Nat.min maxDepth 64 + 1
    runST fun σ => do
      let rPos ← ST.mkRef (σ := σ) (0 : UInt32)
      let kcMeta ← ST.mkRef (σ := σ) initKcMeta
      let kcStrs ← ST.mkRef (σ := σ) initKcStrs
      let j ← parseValST s lim depthBudget ⟨rPos, kcMeta, kcStrs⟩ hLim
      let endPos ← rPos.get
      if endPos == sentinel32 then
        return none
      else if Swar.skipWsFastStr s lim endPos.toUSize hLim == lim then
        return some j
      else
        return none
  else
    none

def parseStringFast (s : String) : Except JsonError Json :=
  match tryParseStringFast s defaultMaxDepth with
  | some j => .ok j
  | none => parseBytesCoreSpec s.toUTF8 defaultMaxDepth true

def parseBytesCoreFast (bs : ByteArray) (maxDepth : Nat := defaultMaxDepth) (skipUtf8Check : Bool := false) :
    Except JsonError Json :=
  if hValid : bs.IsValidUTF8 then
    let s := String.fromUTF8 bs hValid
    match tryParseStringFast s maxDepth with
    | some j => .ok j
    | none => parseBytesCoreSpec bs maxDepth true
  else if skipUtf8Check then
    parseBytesCoreSpec bs maxDepth true
  else
    parseBytesCoreSpec bs maxDepth false

end FastDom

/--
Parse `bs : ByteArray` (assumed already UTF-8 validated if `skipUtf8Check := true`)
into `Json` with maximum container depth `maxDepth`.
-/
@[implemented_by FastDom.parseBytesCoreFast]
def parseBytesCore (bs : ByteArray) (maxDepth : Nat := defaultMaxDepth) (skipUtf8Check : Bool := false) :
    Except JsonError Json :=
  parseBytesCoreSpec bs maxDepth skipUtf8Check

/-- Parse `s : String` directly on its UTF-8 buffer without a `s.toUTF8` copy on the fast path. -/
@[implemented_by FastDom.parseStringFast]
def parseStringCore (s : String) : Except JsonError Json :=
  parseBytesCoreSpec s.toUTF8 defaultMaxDepth true

end Parser

namespace Json

/-- Parse strict RFC 8259 UTF-8 `ByteArray` into `Json` (SWAR + KeyCache fast path). -/
@[inline] def parseBytes (b : ByteArray) : Except JsonError Json :=
  Parser.parseBytesCore b

/-- Parse strict RFC 8259 `String` into `Json` (zero-copy `String` SWAR + KeyCache fast path). -/
@[inline] def parse (s : String) : Except JsonError Json :=
  Parser.parseStringCore s

end Json

end LakeportJson
