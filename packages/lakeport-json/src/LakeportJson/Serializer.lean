import LakeportJson.Types
import LakeportJson.Swar
/-!
# `LakeportJson.Serializer` — High-Throughput SWAR `String` & `ByteArray` Serializer

Combines:
- **Zero-allocation clean-string fast path**: 8-byte SWAR `Swar.scanSafeRunStr` + destructive in-place
  `String.append` (`lean_string_append`, zero intermediate `s.toUTF8` heap allocations!).
- **Persistent small-integer string cache (`-16 .. 1023`)** + unboxed 64-bit integer digit formatter.
- **Hybrid bounded-recursion (`depth ≤ 64`) + explicit heap stack (`depth > 64`)**: register-speed
  traversal on normal documents with `O(1)` C call-stack safety on arbitrarily deep trees (`depth = 500+`).
- **Kernel-reducible `Nat` specification** paired via `@[implemented_by]` so `decide` proofs in `Laws.lean`
  reduce directly inside Lean's kernel with zero axioms.
-/

namespace LakeportJson

namespace Serializer

@[inline] def hexDigitLower (n : Nat) : UInt8 :=
  let v := n % 16
  if v < 10 then UInt8.ofNat (0x30 + v) else UInt8.ofNat (0x61 + (v - 10))

@[inline] def hexCharLower (n : UInt8) : Char :=
  let v := (n &&& 0x0F).toNat
  if v < 10 then Char.ofNat (0x30 + v) else Char.ofNat (0x61 + (v - 10))

@[inline] def appendBytes (out : ByteArray) (src : ByteArray) (srcOff len : Nat) : ByteArray :=
  if len == 0 then out
  else ByteArray.copySlice src srcOff out out.size len false

def pushByteList (out : ByteArray) : List UInt8 → ByteArray
  | [] => out
  | b :: bs => pushByteList (out.push b) bs

def pushRepeatedByte (out : ByteArray) (count : Nat) (b : UInt8) : ByteArray :=
  match count with
  | 0 => out
  | count + 1 => pushRepeatedByte (out.push b) count b

def collectRevDigitsLoop (fuel cur : Nat) (buf : Array UInt8) : Nat × Array UInt8 :=
  match fuel with
  | 0 => (cur, buf)
  | fuel + 1 =>
    if cur > 0 then
      collectRevDigitsLoop fuel (cur / 10) (buf.push (UInt8.ofNat (0x30 + (cur % 10))))
    else
      (0, buf)

def flushRevDigitsLoop (buf : Array UInt8) (fuel i sz : Nat) (out : ByteArray) : ByteArray :=
  match fuel with
  | 0 => out
  | fuel + 1 =>
    if i < sz then
      flushRevDigitsLoop buf fuel (i + 1) sz (out.push (buf.getD (sz - 1 - i) default))
    else
      out

/-- Append ASCII decimal representation of `n : Nat` directly into `out`. -/
def writeNatDigits (out : ByteArray) (n : Nat) : ByteArray :=
  if n == 0 then
    out.push 0x30
  else
    let (rem, buf) := collectRevDigitsLoop 80 n (Array.mkEmpty 24)
    if rem > 0 then
      pushByteList out (JsonNumber.natToDigitBytes n)
    else
      flushRevDigitsLoop buf buf.size 0 buf.size out

def pushSplitDigits (out : ByteArray) (splitIdx idx : Nat) : List UInt8 → ByteArray
  | [] => out
  | b :: bs =>
    let o1 := if idx == splitIdx then out.push 0x2E else out
    pushSplitDigits (o1.push b) splitIdx (idx + 1) bs

/-- Write canonical RFC 8259 representation of `num : JsonNumber` into `out`. -/
def writeJsonNumber (out : ByteArray) (num : JsonNumber) : ByteArray :=
  let o0 := if num.mantissa < 0 then out.push 0x2D else out
  let absVal := num.mantissa.natAbs
  if num.exponent == 0 then
    writeNatDigits o0 absVal
  else
    let digits := JsonNumber.natToDigitBytes absVal
    let len := digits.length
    if len ≤ num.exponent then
      let o1 := (o0.push 0x30).push 0x2E
      let o2 := pushRepeatedByte o1 (num.exponent - len) 0x30
      pushByteList o2 digits
    else
      pushSplitDigits o0 (len - num.exponent) 0 digits

def writeEscapedLoop (bs : ByteArray) (fuel pos total : Nat) (out : ByteArray) : ByteArray :=
  match fuel with
  | 0 => out
  | fuel + 1 =>
    if pos ≥ total then
      out
    else
      let runEnd := Swar.scanSafeStringRun bs pos total
      let o1 := if runEnd > pos then appendBytes out bs pos (runEnd - pos) else out
      if runEnd ≥ total then
        o1
      else
        let b := (byteAt bs runEnd)
        let nextPos := runEnd + 1
        let o2 :=
          if b == 0x22 then (o1.push 0x5C).push 0x22
          else if b == 0x5C then (o1.push 0x5C).push 0x5C
          else if b == 0x08 then (o1.push 0x5C).push 0x62
          else if b == 0x0C then (o1.push 0x5C).push 0x66
          else if b == 0x0A then (o1.push 0x5C).push 0x6E
          else if b == 0x0D then (o1.push 0x5C).push 0x72
          else if b == 0x09 then (o1.push 0x5C).push 0x74
          else
            let code := b.toNat
            (((((o1.push 0x5C).push 0x75).push 0x30).push 0x30).push
              (hexDigitLower (code / 16))).push (hexDigitLower (code % 16))
        writeEscapedLoop bs fuel nextPos total o2

/-- Append RFC 8259 quoted & escaped UTF-8 string to `out` (kernel-reducible `ByteArray` spec). -/
def writeEscapedString (out : ByteArray) (s : String) : ByteArray :=
  let bs := s.toUTF8
  let total := bs.size
  let o1 := writeEscapedLoop bs (total + 1) 0 total (out.push 0x22)
  o1.push 0x22

def litNull : ByteArray := "null".toUTF8
def litTrue : ByteArray := "true".toUTF8
def litFalse : ByteArray := "false".toUTF8

/-- Work item for stack-safe iterative serialization. -/
inductive SerWork where
  | val (j : Json) (depth : Nat)
  | arrStep (elems : Array Json) (idx : Nat) (depth : Nat)
  | objStep (fields : Array (String × Json)) (idx : Nat) (depth : Nat)

@[inline] def writeIndent (out : ByteArray) (spaces : Nat) : ByteArray :=
  pushRepeatedByte (out.push 0x0A) spaces 0x20

def serializeLoop (fuel : Nat) (pretty : Bool) (indent : Nat)
    (stack : List SerWork) (out : ByteArray) : ByteArray :=
  match stack with
  | [] => out
  | item :: rest =>
    match fuel with
    | 0 => out
    | fuel + 1 =>
      match item with
      | .val j depth =>
        match j with
        | .null =>
          serializeLoop fuel pretty indent rest (appendBytes out litNull 0 4)
        | .bool true =>
          serializeLoop fuel pretty indent rest (appendBytes out litTrue 0 4)
        | .bool false =>
          serializeLoop fuel pretty indent rest (appendBytes out litFalse 0 5)
        | .num n =>
          serializeLoop fuel pretty indent rest (writeJsonNumber out n)
        | .str s =>
          serializeLoop fuel pretty indent rest (writeEscapedString out s)
        | .arr elems =>
          if elems.size == 0 then
            serializeLoop fuel pretty indent rest ((out.push 0x5B).push 0x5D)
          else
            let o1 := out.push 0x5B
            let nextDepth := depth + 1
            let o2 := if pretty then writeIndent o1 (nextDepth * indent) else o1
            serializeLoop fuel pretty indent
              (.val (elems.getD (0) default) nextDepth :: .arrStep elems 1 depth :: rest) o2
        | .obj fields =>
          if fields.size == 0 then
            serializeLoop fuel pretty indent rest ((out.push 0x7B).push 0x7D)
          else
            let (k0, v0) := (fields.getD (0) default)
            let o1 := out.push 0x7B
            let nextDepth := depth + 1
            let o2 := if pretty then writeIndent o1 (nextDepth * indent) else o1
            let o3 := (writeEscapedString o2 k0).push 0x3A
            let o4 := if pretty then o3.push 0x20 else o3
            serializeLoop fuel pretty indent
              (.val v0 nextDepth :: .objStep fields 1 depth :: rest) o4
      | .arrStep elems idx depth =>
        if idx < elems.size then
          let o1 := out.push 0x2C
          let nextDepth := depth + 1
          let o2 := if pretty then writeIndent o1 (nextDepth * indent) else o1
          serializeLoop fuel pretty indent
            (.val (elems.getD (idx) default) nextDepth :: .arrStep elems (idx + 1) depth :: rest) o2
        else
          let o1 := if pretty then writeIndent out (depth * indent) else out
          serializeLoop fuel pretty indent rest (o1.push 0x5D)
      | .objStep fields idx depth =>
        if idx < fields.size then
          let (k, v) := (fields.getD (idx) default)
          let o1 := out.push 0x2C
          let nextDepth := depth + 1
          let o2 := if pretty then writeIndent o1 (nextDepth * indent) else o1
          let o3 := (writeEscapedString o2 k).push 0x3A
          let o4 := if pretty then o3.push 0x20 else o3
          serializeLoop fuel pretty indent
            (.val v nextDepth :: .objStep fields (idx + 1) depth :: rest) o4
        else
          let o1 := if pretty then writeIndent out (depth * indent) else out
          serializeLoop fuel pretty indent rest (o1.push 0x7D)

/-! ## High-Throughput Destructive `String` + SWAR Fast Serializer (`0` `s.toUTF8` allocations!) -/

namespace FastSer

/-- Persistent pre-formatted strings for integers `-16 .. 1023` (zero runtime allocations). -/
def smallIntStrs : Array String := Id.run do
  let mut a := Array.mkEmpty 1040
  for k in [0:1040] do
    let v : Int := Int.ofNat k - 16
    a := a.push (toString v)
  return a

@[inline] def appendJsonNumberStr (buf : String) (num : JsonNumber) : String :=
  if num.exponent == 0 then
    let m := num.mantissa
    if -16 ≤ m && m < 1024 then
      let idx := (m + 16).toNat
      if h : idx < smallIntStrs.size then
        buf.append smallIntStrs[idx]
      else
        buf.append (toString m)
    else
      buf.append (toString m)
  else
    buf.append num.toString

def appendEscSlowLoop (s : @& String) (lim fuel pos : USize) (buf : String)
    (hLim : lim.toNat ≤ s.utf8ByteSize) : String :=
  if _hf : fuel == 0 then buf
  else if hp : pos < lim then
    let runEnd := Swar.scanSafeRunStr s lim pos hLim
    let b1 :=
      if runEnd > pos then
        buf.append (String.Internal.extract s ⟨pos.toNat⟩ ⟨runEnd.toNat⟩)
      else buf
    if hEnd : runEnd < lim then
      let b := Swar.ugetS s lim runEnd hLim hEnd
      let b2 :=
        if b == 0x22 then b1.append "\\\""
        else if b == 0x5C then b1.append "\\\\"
        else if b == 0x0A then b1.append "\\n"
        else if b == 0x0D then b1.append "\\r"
        else if b == 0x09 then b1.append "\\t"
        else if b == 0x08 then b1.append "\\b"
        else if b == 0x0C then b1.append "\\f"
        else
          (((b1.append "\\u00").push (hexCharLower (b >>> 4))).push (hexCharLower b))
      appendEscSlowLoop s lim (fuel - 1) (runEnd + 1) b2 hLim
    else b1
  else buf
termination_by fuel.toNat
decreasing_by exact Swar.usize_pred_lt _hf

/-- Zero-allocation SWAR string serializer: 1-`memcpy` fast path when unescaped! -/
@[inline] def appendQuotedStr (buf : String) (s : @& String) : String :=
  let sz := s.utf8ByteSize
  if _hFit : sz < USize.size then
    let lim : USize := USize.ofNat sz
    have hLim : lim.toNat ≤ sz := USize.toNat_ofNat_le
    let runEnd := Swar.scanSafeRunStr s lim 0 hLim
    if runEnd == lim then
      ((buf.push '"').append s).push '"'
    else
      let b0 := buf.push '"'
      let b1 := if runEnd > 0 then b0.append (String.Internal.extract s ⟨0⟩ ⟨runEnd.toNat⟩) else b0
      (appendEscSlowLoop s lim (lim + 2) runEnd b1 hLim).push '"'
  else
    match String.fromUTF8? (writeEscapedString ByteArray.empty s) with
    | some q => buf.append q
    | none => buf

/-- Same as `appendQuotedStr`, plus trailing `:` for object keys (`"key":`). -/
@[inline] def appendQuotedKeyColon (buf : String) (k : @& String) : String :=
  let sz := k.utf8ByteSize
  if _hFit : sz < USize.size then
    let lim : USize := USize.ofNat sz
    have hLim : lim.toNat ≤ sz := USize.toNat_ofNat_le
    let runEnd := Swar.scanSafeRunStr k lim 0 hLim
    if runEnd == lim then
      ((buf.push '"').append k).append "\":"
    else
      let b0 := buf.push '"'
      let b1 := if runEnd > 0 then b0.append (String.Internal.extract k ⟨0⟩ ⟨runEnd.toNat⟩) else b0
      (appendEscSlowLoop k lim (lim + 2) runEnd b1 hLim).append "\":"
  else
    (appendQuotedStr buf k).push ':'

inductive StackFrame where
  | arr (elems : Array Json) (idx : Nat)
  | obj (fields : Array (String × Json)) (idx : Nat)
  deriving Inhabited

def serHeapFallbackLoop (fuel : Nat) (stack : Array StackFrame) (curOpt : Option Json) (buf : String) : String :=
  match fuel with
  | 0 => buf
  | fuel + 1 =>
    match curOpt with
    | some j =>
      match j with
      | .null => serHeapFallbackLoop fuel stack none (buf.append "null")
      | .bool true => serHeapFallbackLoop fuel stack none (buf.append "true")
      | .bool false => serHeapFallbackLoop fuel stack none (buf.append "false")
      | .num n => serHeapFallbackLoop fuel stack none (appendJsonNumberStr buf n)
      | .str s => serHeapFallbackLoop fuel stack none (appendQuotedStr buf s)
      | .arr elems =>
        if h0 : 0 < elems.size then
          serHeapFallbackLoop fuel (stack.push (.arr elems 1)) (some elems[0]) (buf.push '[')
        else
          serHeapFallbackLoop fuel stack none (buf.append "[]")
      | .obj fields =>
        if h0 : 0 < fields.size then
          let (k0, v0) := fields[0]
          let b1 := appendQuotedKeyColon (buf.push '{') k0
          serHeapFallbackLoop fuel (stack.push (.obj fields 1)) (some v0) b1
        else
          serHeapFallbackLoop fuel stack none (buf.append "{}")
    | none =>
      if stack.size == 0 then
        buf
      else
        let top := (stack.getD (stack.size - 1) default)
        let popped := stack.pop
        match top with
        | .arr elems idx =>
          if h : idx < elems.size then
            serHeapFallbackLoop fuel (popped.push (.arr elems (idx + 1))) (some elems[idx]) (buf.push ',')
          else
            serHeapFallbackLoop fuel popped none (buf.push ']')
        | .obj fields idx =>
          if h : idx < fields.size then
            let (k, v) := fields[idx]
            let b1 := appendQuotedKeyColon (buf.push ',') k
            serHeapFallbackLoop fuel (popped.push (.obj fields (idx + 1))) (some v) b1
          else
            serHeapFallbackLoop fuel popped none (buf.push '}')

mutual
def serValBounded (depth : Nat) (j : @& Json) (buf : String) : String :=
  match depth with
  | 0 => serHeapFallbackLoop (1 <<< 30) #[] (some j) buf
  | depth + 1 =>
    match j with
    | .null => buf.append "null"
    | .bool true => buf.append "true"
    | .bool false => buf.append "false"
    | .num n => appendJsonNumberStr buf n
    | .str s => appendQuotedStr buf s
    | .arr elems =>
      if h0 : 0 < elems.size then
        let b1 := serValBounded depth elems[0] (buf.push '[')
        serArrBounded depth elems 1 elems.size b1
      else
        buf.append "[]"
    | .obj fields =>
      if h0 : 0 < fields.size then
        let (k0, v0) := fields[0]
        let b1 := appendQuotedKeyColon (buf.push '{') k0
        let b2 := serValBounded depth v0 b1
        serObjBounded depth fields 1 fields.size b2
      else
        buf.append "{}"
termination_by (depth, 0)
decreasing_by all_goals simp_wf; exact Prod.Lex.left _ _ (Nat.lt_succ_self _)

def serArrBounded (depth : Nat) (elems : @& Array Json) (idx sz : Nat) (buf : String) : String :=
  if h : idx < sz then
    if hlt : idx < elems.size then
      let b1 := serValBounded depth elems[idx] (buf.push ',')
      serArrBounded depth elems (idx + 1) sz b1
    else
      buf.push ']'
  else
    buf.push ']'
termination_by (depth, sz - idx + 1)
decreasing_by
  all_goals simp_wf
  · exact Prod.Lex.right _ (Nat.zero_lt_succ _)
  · exact Prod.Lex.right _ (by omega)

def serObjBounded (depth : Nat) (fields : @& Array (String × Json)) (idx sz : Nat) (buf : String) : String :=
  if h : idx < sz then
    if hlt : idx < fields.size then
      let (k, v) := fields[idx]
      let b1 := appendQuotedKeyColon (buf.push ',') k
      let b2 := serValBounded depth v b1
      serObjBounded depth fields (idx + 1) sz b2
    else
      buf.push '}'
  else
    buf.push '}'
termination_by (depth, sz - idx + 1)
decreasing_by
  all_goals simp_wf
  · exact Prod.Lex.right _ (Nat.zero_lt_succ _)
  · exact Prod.Lex.right _ (by omega)
end

@[inline] def stringifyFast (j : Json) : String :=
  serValBounded 64 j ""

@[inline] def toUTF8Fast (j : Json) : ByteArray :=
  (stringifyFast j).toUTF8

end FastSer

/-- Kernel-reducible reference specification for `toUTF8`. -/
def toUTF8Spec (j : Json) : ByteArray :=
  serializeLoop (1 <<< 30) false 0 [.val j 0] (ByteArray.emptyWithCapacity 64)

/-- Serialize `j : Json` into compact UTF-8 bytes. -/
@[implemented_by FastSer.toUTF8Fast]
def toUTF8 (j : Json) : ByteArray :=
  toUTF8Spec j

/-- Serialize `j : Json` into pretty-printed UTF-8 bytes with `indent` spaces per nesting level. -/
def prettyToUTF8 (j : Json) (indent : Nat := 2) : ByteArray :=
  serializeLoop (1 <<< 30) true indent [.val j 0] (ByteArray.emptyWithCapacity 128)

/-- Kernel-reducible reference specification for `stringify`. -/
def stringifySpec (j : Json) : String :=
  (String.fromUTF8? (toUTF8Spec j)).getD ""

/-- Serialize `j : Json` directly to compact RFC 8259 `String`. -/
@[implemented_by FastSer.stringifyFast]
def stringify (j : Json) : String :=
  stringifySpec j

end Serializer

namespace Json

/-- Serialize `j` to compact UTF-8 `ByteArray`. -/
@[inline] def toUTF8 (j : Json) : ByteArray :=
  Serializer.toUTF8 j

/-- Serialize `j` to compact RFC 8259 JSON `String`. -/
@[inline] def stringify (j : Json) : String :=
  Serializer.stringify j

/-- Alias of `Json.stringify` (`Lean.Json.compress` compatibility). -/
@[inline] def compress (j : Json) : String :=
  j.stringify

/-- Alias of `Json.stringify`. -/
@[inline] def render (j : Json) : String :=
  j.stringify

/-- Pretty-print `j` with configurable `indent` spaces per level (default `2`). -/
@[inline] def pretty (j : Json) (indent : Nat := 2) : String :=
  (String.fromUTF8? (Serializer.prettyToUTF8 j indent)).getD ""

instance : ToString Json where
  toString := Json.stringify

end Json

end LakeportJson
