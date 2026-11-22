import LakeportXml.Swar
import LakeportXml.Serializer
/-!
# `LakeportXml.Parser` — Iterative Stack-Safe XML 1.0 + Namespaces Parser & Entity Unescaper

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).
Deterministic `XmlErrorKind.forbiddenDtd` rejection of `<!DOCTYPE` / `<!ENTITY` eliminates
XXE and Billion Laughs expansion attacks by construction.
-/
namespace LakeportXml

/-! ## Pure Specification Entity Unescaper (Paired with `escapeXmlText` in `Laws.lean`) -/

private def parseHexDigitChar? (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n ∧ n < 58 then some (n - 48)
  else if 65 ≤ n ∧ n ≤ 70 then some (n - 55)
  else if 97 ≤ n ∧ n ≤ 102 then some (n - 87)
  else none

private def isValidXmlScalar (code : Nat) : Bool :=
  code == 0x09 || code == 0x0A || code == 0x0D ||
  (0x20 ≤ code && code ≤ 0xD7FF) ||
  (0xE000 ≤ code && code ≤ 0xFFFD) ||
  (0x10000 ≤ code && code ≤ 0x10FFFF)

private def takeUntilSemicolon : List Char → Option (List Char × List Char)
  | [] => none
  | c :: cs =>
    if c == ';' then
      some ([], cs)
    else
      match takeUntilSemicolon cs with
      | some (body, rest) => some (c :: body, rest)
      | none => none

private theorem takeUntilSemicolon_len {cs body rest : List Char}
    (h : takeUntilSemicolon cs = some (body, rest)) : rest.length < cs.length := by
  induction cs generalizing body with
  | nil => simp [takeUntilSemicolon] at h
  | cons c tail ih =>
    simp only [takeUntilSemicolon] at h
    split at h
    · simp at h
      rcases h with ⟨_, rfl⟩
      simp
    · split at h
      · rename_i b r heq
        simp at h
        rcases h with ⟨_, rfl⟩
        have hlt := ih heq
        simp
        omega
      · simp at h

private def parseHexCharsAcc : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    match parseHexDigitChar? c with
    | some d =>
      let next := acc * 16 + d
      if next > 0x10FFFF then none else parseHexCharsAcc cs next
    | none => none

private def parseDecCharsAcc : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    match xmlCharDigit? c with
    | some d =>
      let next := acc * 10 + d
      if next > 0x10FFFF then none else parseDecCharsAcc cs next
    | none => none

/-- Unescape XML predefined entities (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`) and numeric refs on `List Char`. -/
def unescapeXmlChars : List Char → Except XmlError (List Char)
  | [] => .ok []
  | '&' :: 'a' :: 'm' :: 'p' :: ';' :: rest => do
    let tail ← unescapeXmlChars rest
    return '&' :: tail
  | '&' :: 'l' :: 't' :: ';' :: rest => do
    let tail ← unescapeXmlChars rest
    return '<' :: tail
  | '&' :: 'g' :: 't' :: ';' :: rest => do
    let tail ← unescapeXmlChars rest
    return '>' :: tail
  | '&' :: 'q' :: 'u' :: 'o' :: 't' :: ';' :: rest => do
    let tail ← unescapeXmlChars rest
    return '"' :: tail
  | '&' :: 'a' :: 'p' :: 'o' :: 's' :: ';' :: rest => do
    let tail ← unescapeXmlChars rest
    return '\'' :: tail
  | '&' :: rest =>
    match hsemi : takeUntilSemicolon rest with
    | none => .error (XmlError.mkSimple .invalidEntity "unterminated entity reference")
    | some (body, afterSemi) =>
      have _hlen : afterSemi.length < rest.length := takeUntilSemicolon_len hsemi
      match body with
      | '#' :: 'x' :: hexDigits =>
        if hexDigits.isEmpty then
          .error (XmlError.mkSimple .invalidCharRef "empty hex character reference")
        else
          match parseHexCharsAcc hexDigits 0 with
          | some code =>
            if isValidXmlScalar code then do
              let tail ← unescapeXmlChars afterSemi
              return Char.ofNat code :: tail
            else
              .error (XmlError.mkSimple .invalidCharRef s!"invalid XML Unicode scalar 0x{Nat.toDigits 16 code |> String.ofList}")
          | none =>
            .error (XmlError.mkSimple .invalidCharRef "malformed hex character reference")
      | '#' :: decDigits =>
        if decDigits.isEmpty then
          .error (XmlError.mkSimple .invalidCharRef "empty decimal character reference")
        else
          match parseDecCharsAcc decDigits 0 with
          | some code =>
            if isValidXmlScalar code then do
              let tail ← unescapeXmlChars afterSemi
              return Char.ofNat code :: tail
            else
              .error (XmlError.mkSimple .invalidCharRef s!"invalid XML Unicode scalar {code}")
          | none =>
            .error (XmlError.mkSimple .invalidCharRef "malformed decimal character reference")
      | entName =>
        .error (XmlError.mkSimple .invalidEntity s!"unknown or forbidden XML entity '&{String.ofList entName};'")
  | c :: rest => do
    let tail ← unescapeXmlChars rest
    return c :: tail
termination_by cs => cs.length
decreasing_by all_goals simp_all; try omega

/-- Unescape XML predefined entities and numeric character references in `s : String`. -/
def unescapeXmlEntities (s : String) : Except XmlError String := do
  let cs ← unescapeXmlChars s.toList
  return String.ofList cs

/-! ## High-Throughput SWAR `ByteArray` Scanner & Unescaper Primitives -/

namespace Parser

@[inline] def isXmlSpace (c : UInt8) : Bool :=
  c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D

private def skipSpaceLoop : Nat → ByteArray → Nat → Nat → Nat
  | 0, _, pos, _ => pos
  | fuel + 1, b, pos, stop =>
    if pos < stop then
      if hb : pos < b.size then
        if isXmlSpace b[pos] then
          skipSpaceLoop fuel b (pos + 1) stop
        else
          pos
      else
        pos
    else
      pos

@[inline] def skipSpace (b : ByteArray) (pos stop : Nat) : Nat :=
  skipSpaceLoop (stop - pos) b pos stop

@[inline] def isNameStartByte (c : UInt8) : Bool :=
  (0x41 ≤ c && c ≤ 0x5A) || (0x61 ≤ c && c ≤ 0x7A) || c == 0x5F || c == 0x3A || c ≥ 0x80

@[inline] def isNameByte (c : UInt8) : Bool :=
  isNameStartByte c || (0x30 ≤ c && c ≤ 0x39) || c == 0x2D || c == 0x2E

@[inline] def pushUtf8Scalar (dst : ByteArray) (code : Nat) : ByteArray :=
  if code < 0x80 then
    dst.push code.toUInt8
  else if code < 0x800 then
    let b0 := (0xC0 ||| (code >>> 6)).toUInt8
    let b1 := (0x80 ||| (code &&& 0x3F)).toUInt8
    (dst.push b0).push b1
  else if code < 0x10000 then
    let b0 := (0xE0 ||| (code >>> 12)).toUInt8
    let b1 := (0x80 ||| ((code >>> 6) &&& 0x3F)).toUInt8
    let b2 := (0x80 ||| (code &&& 0x3F)).toUInt8
    ((dst.push b0).push b1).push b2
  else
    let b0 := (0xF0 ||| (code >>> 18)).toUInt8
    let b1 := (0x80 ||| ((code >>> 12) &&& 0x3F)).toUInt8
    let b2 := (0x80 ||| ((code >>> 6) &&& 0x3F)).toUInt8
    let b3 := (0x80 ||| (code &&& 0x3F)).toUInt8
    (((dst.push b0).push b1).push b2).push b3

private def parseDecBytesLoop : Nat → ByteArray → Nat → Nat → Nat → Option Nat
  | 0, _, pos, semi, acc => if pos < semi then none else some acc
  | fuel + 1, b, pos, semi, acc =>
    if pos < semi then
      if hb : pos < b.size then
        let c := b[pos]
        if 0x30 ≤ c && c ≤ 0x39 then
          let next := acc * 10 + (c - 0x30).toNat
          if next > 0x10FFFF then none
          else parseDecBytesLoop fuel b (pos + 1) semi next
        else
          none
      else none
    else
      some acc

private def parseHexBytesLoop : Nat → ByteArray → Nat → Nat → Nat → Option Nat
  | 0, _, pos, semi, acc => if pos < semi then none else some acc
  | fuel + 1, b, pos, semi, acc =>
    if pos < semi then
      if hb : pos < b.size then
        let c := b[pos]
        let d? :=
          if 0x30 ≤ c && c ≤ 0x39 then some (c - 0x30).toNat
          else if 0x41 ≤ c && c ≤ 0x46 then some ((c - 0x41).toNat + 10)
          else if 0x61 ≤ c && c ≤ 0x66 then some ((c - 0x61).toNat + 10)
          else none
        match d? with
        | some d =>
          let next := acc * 16 + d
          if next > 0x10FFFF then none
          else parseHexBytesLoop fuel b (pos + 1) semi next
        | none => none
      else none
    else
      some acc

private def decodeEntityAt (b : ByteArray) (ampPos semiPos : Nat) (dst : ByteArray) :
    Except XmlError ByteArray :=
  let len := semiPos - (ampPos + 1)
  let s := ampPos + 1
  if len == 0 then
    .error (XmlError.atBytes b ampPos .invalidEntity "empty '&;' entity reference")
  else if len == 2 && (byteAt b (s)) == 0x6C && (byteAt b (s + 1)) == 0x74 then -- lt
    .ok (dst.push 0x3C)
  else if len == 2 && (byteAt b (s)) == 0x67 && (byteAt b (s + 1)) == 0x74 then -- gt
    .ok (dst.push 0x3E)
  else if len == 3 && (byteAt b (s)) == 0x61 && (byteAt b (s + 1)) == 0x6D && (byteAt b (s + 2)) == 0x70 then -- amp
    .ok (dst.push 0x26)
  else if len == 4 && (byteAt b (s)) == 0x71 && (byteAt b (s + 1)) == 0x75 && (byteAt b (s + 2)) == 0x6F && (byteAt b (s + 3)) == 0x74 then -- quot
    .ok (dst.push 0x22)
  else if len == 4 && (byteAt b (s)) == 0x61 && (byteAt b (s + 1)) == 0x70 && (byteAt b (s + 2)) == 0x6F && (byteAt b (s + 3)) == 0x73 then -- apos
    .ok (dst.push 0x27)
  else if (byteAt b (s)) == 0x23 then -- '#'
    if len ≥ 2 && (byteAt b (s + 1)) == 0x78 then -- '#x'
      if len == 2 then
        .error (XmlError.atBytes b ampPos .invalidCharRef "empty hexadecimal character reference '&#x;'")
      else
        match parseHexBytesLoop (semiPos - (s + 2)) b (s + 2) semiPos 0 with
        | some code =>
          if isValidXmlScalar code then
            .ok (pushUtf8Scalar dst code)
          else
            .error (XmlError.atBytes b ampPos .invalidCharRef s!"character reference out of XML 1.0 scalar range: {code}")
        | none =>
          .error (XmlError.atBytes b ampPos .invalidCharRef "invalid hexadecimal character reference")
    else if len == 1 then
      .error (XmlError.atBytes b ampPos .invalidCharRef "empty decimal character reference '&#;'")
    else
      match parseDecBytesLoop (semiPos - (s + 1)) b (s + 1) semiPos 0 with
      | some code =>
        if isValidXmlScalar code then
          .ok (pushUtf8Scalar dst code)
        else
          .error (XmlError.atBytes b ampPos .invalidCharRef s!"character reference out of XML 1.0 scalar range: {code}")
      | none =>
        .error (XmlError.atBytes b ampPos .invalidCharRef "invalid decimal character reference")
  else
    let ent := utf8ToString (b.extract s semiPos)
    .error (XmlError.atBytes b ampPos .invalidEntity s!"unknown or undeclared entity '&{ent};'")

private def unescapeBytesLoop : Nat → ByteArray → Nat → Nat → ByteArray → Except XmlError ByteArray
  | 0, _, _, _, dst => .ok dst
  | fuel + 1, b, pos, stop, dst =>
    if pos < stop then
      let hit := Swar.scanByteSwar b pos stop 0x26 -- '&'
      let runLen := if hit ≥ pos then hit - pos else 0
      let dst := Serializer.appendSlice dst b pos runLen
      if hit < stop then
        if hit ≥ pos then
          let semi := Swar.scanByteSwar b (hit + 1) stop 0x3B -- ';'
          if semi < stop && semi > hit then
            match decodeEntityAt b hit semi dst with
            | .ok dst' => unescapeBytesLoop fuel b (semi + 1) stop dst'
            | .error e => .error e
          else
            .error (XmlError.atBytes b hit .invalidEntity "unterminated '&' entity reference (missing ';')")
        else
          .error (XmlError.atBytes b pos .invalidEntity "internal scan offset invariant")
      else
        .ok dst
    else
      .ok dst

/--
Unescape `b[start..stop]` into a UTF-8 `String` (assuming `b` has passed UTF-8 validation).
Zero-copy fast path when no `'&'` byte occurs in `b[start..stop]`.
-/
def unescapeSlice (b : ByteArray) (start stop : Nat) : Except XmlError String :=
  if start ≥ stop then
    .ok ""
  else
    let firstAmp := Swar.scanByteSwar b start stop 0x26
    if firstAmp ≥ stop then
      .ok (utf8ToString (b.extract start stop))
    else do
      let cap := stop - start
      let init := Serializer.appendSlice (ByteArray.emptyWithCapacity cap) b start (firstAmp - start)
      let semi := Swar.scanByteSwar b (firstAmp + 1) stop 0x3B
      if semi < stop && semi > firstAmp then
        let dst ← decodeEntityAt b firstAmp semi init
        let rem := stop - (semi + 1)
        let full ← unescapeBytesLoop rem b (semi + 1) stop dst
        return utf8ToString full
      else
        .error (XmlError.atBytes b firstAmp .invalidEntity "unterminated '&' entity reference (missing ';')")

/-! ## Qualified Name (`NCName` / `NCName:NCName`) Scanner -/

private def scanNameCharsLoop : Nat → ByteArray → Nat → Nat → Option Nat →
    Except XmlError (Nat × Option Nat)
  | 0, _, pos, _, colonPos? => .ok (pos, colonPos?)
  | fuel + 1, b, pos, stop, colonPos? =>
    if pos < stop then
      if hb : pos < b.size then
        let c := b[pos]
        if c == 0x3A then
          match colonPos? with
          | some _ =>
            .error (XmlError.atBytes b pos .invalidName "multiple ':' colons in XML QName are forbidden by XML Namespaces 1.0")
          | none =>
            scanNameCharsLoop fuel b (pos + 1) stop (some pos)
        else if isNameByte c then
          scanNameCharsLoop fuel b (pos + 1) stop colonPos?
        else
          .ok (pos, colonPos?)
      else
        .ok (pos, colonPos?)
    else
      .ok (pos, colonPos?)

/-- Scan an XML Namespaces 1.0 `QName` starting at `pos`, returning `(endPos, colonPos?)`. -/
def scanQName (b : ByteArray) (pos stop : Nat) : Except XmlError (Nat × Option Nat) :=
  if pos ≥ stop || pos ≥ b.size then
    .error (XmlError.atBytes b pos .unexpectedEof "expected XML name")
  else
    let c0 := (byteAt b (pos))
    if !isNameStartByte c0 || c0 == 0x3A then
      .error (XmlError.atBytes b pos .invalidName "invalid XML name start character")
    else do
      let (endPos, colonPos?) ← scanNameCharsLoop (stop - (pos + 1)) b (pos + 1) stop none
      match colonPos? with
      | none => .ok (endPos, none)
      | some col =>
        if col + 1 ≥ endPos then
          .error (XmlError.atBytes b col .invalidName "trailing ':' in XML QName with empty localName")
        else
          let locStart := (byteAt b (col + 1))
          if !isNameStartByte locStart || locStart == 0x3A then
            .error (XmlError.atBytes b (col + 1) .invalidName "invalid localName start character after ':'")
          else
            .ok (endPos, some col)

/-- Materialize `XmlName` from validated `b[start..endPos]` and optional `colonPos?`. -/
@[inline] def sliceXmlName (b : ByteArray) (start endPos : Nat) (colonPos? : Option Nat) : XmlName :=
  match colonPos? with
  | none => { prefix? := none, localName := utf8ToString (b.extract start endPos) }
  | some col =>
    { prefix? := some (utf8ToString (b.extract start col))
      localName := utf8ToString (b.extract (col + 1) endPos) }

/-! ## Attribute List Scanner with Duplicate Rejection -/

private def hasAttrNameLoop : Nat → Array XmlAttr → XmlName → Nat → Bool
  | 0, _, _, _ => false
  | fuel + 1, as, n, i =>
    if h : i < as.size then
      let a := as[i]
      if a.name == n then true else hasAttrNameLoop fuel as n (i + 1)
    else
      false

@[inline] private def hasAttrName (as : Array XmlAttr) (n : XmlName) : Bool :=
  hasAttrNameLoop as.size as n 0

private def parseAttrsLoop : Nat → ByteArray → Nat → Nat → Array XmlAttr →
    Except XmlError (Array XmlAttr × Bool × Nat)
  | 0, b, pos, _, _ =>
    .error (XmlError.atBytes b pos .unexpectedEof "unterminated start tag")
  | fuel + 1, b, pos, stop, acc =>
    if pos < stop then
      let p := skipSpace b pos stop
      if p < stop then
        if hb : p < b.size then
          let c := b[p]
          if c == 0x3E then -- '>'
            .ok (acc, false, p + 1)
          else if c == 0x2F then -- '/>'
            if p + 1 < stop && p + 1 < b.size && (byteAt b (p + 1)) == 0x3E then
              .ok (acc, true, p + 2)
            else if p + 1 ≥ stop then
              .error (XmlError.atBytes b p .unexpectedEof "unterminated self-closing tag '/>'")
            else
              .error (XmlError.atBytes b p .invalidSyntax "expected '>' after '/' in self-closing tag")
          else do
            if p == pos && acc.size > 0 then
              .error (XmlError.atBytes b p .invalidSyntax "whitespace required between XML attributes")
            let (nameEnd, colon?) ← scanQName b p stop
            let attrName := sliceXmlName b p nameEnd colon?
            if hasAttrName acc attrName then
              .error (XmlError.atBytes b p .duplicateAttribute s!"duplicate attribute '{attrName.qname}'")
            let eqPos := skipSpace b nameEnd stop
            if eqPos ≥ stop || eqPos ≥ b.size || (byteAt b (eqPos)) != 0x3D then
              let k := if eqPos ≥ stop then XmlErrorKind.unexpectedEof else .invalidSyntax
              .error (XmlError.atBytes b eqPos k s!"expected '=' after attribute '{attrName.qname}'")
            let qPos := skipSpace b (eqPos + 1) stop
            if qPos ≥ stop || qPos ≥ b.size then
              .error (XmlError.atBytes b qPos .unexpectedEof s!"expected quoted value for attribute '{attrName.qname}'")
            let quote := (byteAt b (qPos))
            if quote != 0x22 && quote != 0x27 then
              .error (XmlError.atBytes b qPos .invalidSyntax s!"attribute '{attrName.qname}' value must be quoted with '\"' or \"'\"")
            let valStart := qPos + 1
            let closeQuote := Swar.scanByteSwar b valStart stop quote
            if closeQuote ≥ stop then
              .error (XmlError.atBytes b qPos .unexpectedEof s!"unterminated attribute value for '{attrName.qname}'")
            let ltInVal := Swar.scanByteSwar b valStart closeQuote 0x3C
            if ltInVal < closeQuote then
              .error (XmlError.atBytes b ltInVal .invalidSyntax "raw '<' is forbidden inside XML attribute values (use '&lt;')")
            let valStr ← unescapeSlice b valStart closeQuote
            let nextPos := closeQuote + 1
            parseAttrsLoop fuel b nextPos stop (acc.push { name := attrName, value := valStr })
        else
          .error (XmlError.atBytes b p .unexpectedEof "unterminated start tag")
      else
        .error (XmlError.atBytes b p .unexpectedEof "unterminated start tag")
    else
      .error (XmlError.atBytes b pos .unexpectedEof "unterminated start tag")

/-- Parse `<ns:tag ...>` or `<ns:tag .../>` starting at `pos` (`b[pos] == '<'`). -/
def parseOpenOrSelfTag (b : ByteArray) (pos stop : Nat) :
    Except XmlError (XmlName × Array XmlAttr × Bool × Nat) := do
  let (nameEnd, colon?) ← scanQName b (pos + 1) stop
  let elemName := sliceXmlName b (pos + 1) nameEnd colon?
  if nameEnd < stop && nameEnd < b.size then
    let c := (byteAt b (nameEnd))
    if c == 0x3E then
      return (elemName, #[], false, nameEnd + 1)
    else if c == 0x2F then
      if nameEnd + 1 < stop && nameEnd + 1 < b.size && (byteAt b (nameEnd + 1)) == 0x3E then
        return (elemName, #[], true, nameEnd + 2)
      else if nameEnd + 1 ≥ stop then
        .error (XmlError.atBytes b nameEnd .unexpectedEof "unterminated '/>'")
      else
        .error (XmlError.atBytes b nameEnd .invalidSyntax "expected '>' after '/'")
    else if !isXmlSpace c then
      .error (XmlError.atBytes b nameEnd .invalidName "unexpected character after element name")
    else do
      let (attrs, selfClose, nextPos) ← parseAttrsLoop (stop - nameEnd + 1) b nameEnd stop #[]
      return (elemName, attrs, selfClose, nextPos)
  else
    .error (XmlError.atBytes b pos .unexpectedEof s!"unterminated opening tag '<{elemName.qname}'")

/-- Parse `</ns:tag>` starting at `pos` (`b[pos] == '<'` and `b[pos+1] == '/'`). -/
def parseCloseTag (b : ByteArray) (pos stop : Nat) : Except XmlError (XmlName × Nat) := do
  let (nameEnd, colon?) ← scanQName b (pos + 2) stop
  let closeName := sliceXmlName b (pos + 2) nameEnd colon?
  let p := skipSpace b nameEnd stop
  if p < stop && p < b.size && (byteAt b (p)) == 0x3E then
    return (closeName, p + 1)
  else if p ≥ stop then
    .error (XmlError.atBytes b pos .unexpectedEof s!"unterminated closing tag '</{closeName.qname}'")
  else
    .error (XmlError.atBytes b p .invalidSyntax s!"expected '>' in closing tag '</{closeName.qname}>'")

/-! ## Comments (`<!--...-->`), `<![CDATA[...]]>`, Prolog (`<?xml...?>`) & DTD Rejection -/

private def scanCommentEndLoop : Nat → ByteArray → Nat → Nat → Nat →
    Except XmlError (Nat × Nat)
  | 0, b, _, _, openOff =>
    .error (XmlError.atBytes b openOff .unexpectedEof "unterminated XML comment")
  | fuel + 1, b, pos, stop, openOff =>
    if pos < stop then
      let hit := Swar.scanByteSwar b pos stop 0x2D -- '-'
      if hit < stop then
        if hit + 1 < stop && hit + 1 < b.size then
          if (byteAt b (hit + 1)) == 0x2D then
            if hit + 2 < stop && hit + 2 < b.size then
              if (byteAt b (hit + 2)) == 0x3E then
                .ok (hit, hit + 3)
              else
                .error (XmlError.atBytes b hit .invalidComment "'--' is forbidden inside XML 1.0 comments")
            else
              .error (XmlError.atBytes b openOff .unexpectedEof "unterminated XML comment")
          else
            let next := if hit + 1 > pos then hit + 1 else pos + 1
            scanCommentEndLoop fuel b next stop openOff
        else
          .error (XmlError.atBytes b openOff .unexpectedEof "unterminated XML comment")
      else
        .error (XmlError.atBytes b openOff .unexpectedEof "unterminated XML comment")
    else
      .error (XmlError.atBytes b openOff .unexpectedEof "unterminated XML comment")

/-- Parse `<!-- ... -->` starting at `pos` (`b[pos..pos+4] == "<!--"`). Returns `(bodyStart, bodyEnd, nextPos)`. -/
def parseCommentSpan (b : ByteArray) (pos stop : Nat) : Except XmlError (Nat × Nat × Nat) := do
  let bodyStart := pos + 4
  let (bodyEnd, nextPos) ← scanCommentEndLoop (stop - bodyStart + 1) b bodyStart stop pos
  return (bodyStart, bodyEnd, nextPos)

private def scanCdataEndLoop : Nat → ByteArray → Nat → Nat → Nat →
    Except XmlError (Nat × Nat)
  | 0, b, _, _, openOff =>
    .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<![CDATA[' section")
  | fuel + 1, b, pos, stop, openOff =>
    if pos < stop then
      let hit := Swar.scanByteSwar b pos stop 0x5D -- ']'
      if hit < stop then
        if hit + 2 < stop && hit + 2 < b.size then
          if (byteAt b (hit + 1)) == 0x5D && (byteAt b (hit + 2)) == 0x3E then
            .ok (hit, hit + 3)
          else
            let next := if hit + 1 > pos then hit + 1 else pos + 1
            scanCdataEndLoop fuel b next stop openOff
        else if hit + 1 < stop && hit + 1 > pos then
          scanCdataEndLoop fuel b (hit + 1) stop openOff
        else
          .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<![CDATA[' section")
      else
        .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<![CDATA[' section")
    else
      .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<![CDATA[' section")

/-- Parse `<![CDATA[ ... ]]>` starting at `pos`. Returns `(bodyStart, bodyEnd, nextPos)`. -/
def parseCdataSpan (b : ByteArray) (pos stop : Nat) : Except XmlError (Nat × Nat × Nat) := do
  let bodyStart := pos + 9
  let (bodyEnd, nextPos) ← scanCdataEndLoop (stop - bodyStart + 1) b bodyStart stop pos
  return (bodyStart, bodyEnd, nextPos)

@[inline] private def asciiUpper (c : UInt8) : UInt8 :=
  if 0x61 ≤ c && c ≤ 0x7A then c - 0x20 else c

private def hasPrefixUpperLoop : Nat → ByteArray → Nat → ByteArray → Nat → Bool
  | 0, _, _, _, _ => true
  | fuel + 1, b, pos, pat, i =>
    if asciiUpper (byteAt b (pos + i)) != (byteAt pat (i)) then false
    else hasPrefixUpperLoop fuel b pos pat (i + 1)

private def hasPrefixUpper (b : ByteArray) (pos stop : Nat) (pat : ByteArray) : Bool :=
  if pos + pat.size > stop || pos + pat.size > b.size then
    false
  else
    hasPrefixUpperLoop pat.size b pos pat 0

private def patDoctype : ByteArray := "<!DOCTYPE".toUTF8
private def patEntity  : ByteArray := "<!ENTITY".toUTF8
private def patElement : ByteArray := "<!ELEMENT".toUTF8
private def patAttlist : ByteArray := "<!ATTLIST".toUTF8
private def patNotation : ByteArray := "<!NOTATION".toUTF8
private def patCdata   : ByteArray := "<![CDATA[".toUTF8

/-- Classify and parse any `<!...` construct at `pos` (`b[pos] == '<'`, `b[pos+1] == '!'`). -/
inductive BangItem where
  | comment (bodyStart bodyEnd nextPos : Nat)
  | cdata (bodyStart bodyEnd nextPos : Nat)

def parseBangConstruct (b : ByteArray) (pos stop : Nat) : Except XmlError BangItem :=
  if pos + 3 < stop && pos + 3 < b.size && (byteAt b (pos + 2)) == 0x2D && (byteAt b (pos + 3)) == 0x2D then do
    let (s, e, next) ← parseCommentSpan b pos stop
    return .comment s e next
  else if pos + 9 ≤ stop && pos + 9 ≤ b.size &&
      (byteAt b (pos + 2)) == 0x5B && (byteAt b (pos + 3)) == 0x43 && (byteAt b (pos + 4)) == 0x44 &&
      (byteAt b (pos + 5)) == 0x41 && (byteAt b (pos + 6)) == 0x54 && (byteAt b (pos + 7)) == 0x41 && (byteAt b (pos + 8)) == 0x5B then do
    let (s, e, next) ← parseCdataSpan b pos stop
    return .cdata s e next
  else if hasPrefixUpper b pos stop patDoctype ||
          hasPrefixUpper b pos stop patEntity ||
          hasPrefixUpper b pos stop patElement ||
          hasPrefixUpper b pos stop patAttlist ||
          hasPrefixUpper b pos stop patNotation then
    .error (XmlError.atBytes b pos .forbiddenDtd
      "DTD / DOCTYPE / ENTITY declarations are strictly forbidden (XXE & Billion Laughs protection)")
  else if pos + 2 ≥ stop then
    .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<!' markup")
  else if (byteAt b (pos + 2)) == 0x2D then
    if pos + 3 ≥ stop then
      .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<!--' comment")
    else
      .error (XmlError.atBytes b pos .invalidComment "malformed '<!-' comment opener")
  else if (byteAt b (pos + 2)) == 0x5B then
    let rem := stop - pos
    if rem < 9 && patCdata.extract 0 rem == b.extract pos stop then
      .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<![CDATA[' opener")
    else
      .error (XmlError.atBytes b pos .invalidCdata "malformed '<![...'; expected '<![CDATA['")
  else
    .error (XmlError.atBytes b pos .forbiddenDtd
      "markup declarations '<!...>' are forbidden (XXE & DTD protection)")

/-! ## Processing Instructions (`<?...?>`) & XML Prolog (`<?xml ...?>`) -/

private def scanPiEndLoop : Nat → ByteArray → Nat → Nat → Nat → Except XmlError (Nat × Nat)
  | 0, b, _, _, openOff =>
    .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<?' processing instruction")
  | fuel + 1, b, pos, stop, openOff =>
    if pos < stop then
      let hit := Swar.scanByteSwar b pos stop 0x3F -- '?'
      if hit < stop then
        if hit + 1 < stop && hit + 1 < b.size then
          if (byteAt b (hit + 1)) == 0x3E then
            .ok (hit, hit + 2)
          else
            let next := if hit + 1 > pos then hit + 1 else pos + 1
            scanPiEndLoop fuel b next stop openOff
        else
          .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<?' processing instruction")
      else
        .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<?' processing instruction")
    else
      .error (XmlError.atBytes b openOff .unexpectedEof "unterminated '<?' processing instruction")

/-- True iff `b[pos..]` begins `<?xml` followed by whitespace or `?>`. -/
def isXmlDeclAt (b : ByteArray) (pos stop : Nat) : Bool :=
  if pos + 5 < stop && pos + 5 < b.size then
    (byteAt b (pos)) == 0x3C && (byteAt b (pos + 1)) == 0x3F &&
    (byteAt b (pos + 2)) == 0x78 && (byteAt b (pos + 3)) == 0x6D && (byteAt b (pos + 4)) == 0x6C &&
    (isXmlSpace (byteAt b (pos + 5)) || (byteAt b (pos + 5)) == 0x3F)
  else
    false

private def parsePrologAttrsLoop : Nat → ByteArray → Nat → Nat → Array (String × String) →
    Except XmlError (Array (String × String))
  | 0, _, _, _, acc => .ok acc
  | fuel + 1, b, pos, bodyEnd, acc =>
    if pos < bodyEnd then
      let p := skipSpace b pos bodyEnd
      if p < bodyEnd then do
        if p == pos && acc.size > 0 then
          .error (XmlError.atBytes b p .invalidProlog "whitespace required between XML declaration pseudo-attributes")
        let (nameEnd, colon?) ← scanQName b p bodyEnd
        if colon?.isSome then
          .error (XmlError.atBytes b p .invalidProlog "XML declaration attributes cannot have namespace prefixes")
        let key := utf8ToString (b.extract p nameEnd)
        let eqPos := skipSpace b nameEnd bodyEnd
        if eqPos ≥ bodyEnd || (byteAt b (eqPos)) != 0x3D then
          .error (XmlError.atBytes b eqPos .invalidProlog s!"expected '=' after '{key}' in XML declaration")
        let qPos := skipSpace b (eqPos + 1) bodyEnd
        if qPos ≥ bodyEnd then
          .error (XmlError.atBytes b qPos .invalidProlog s!"expected quoted value for '{key}' in XML declaration")
        let quote := (byteAt b (qPos))
        if quote != 0x22 && quote != 0x27 then
          .error (XmlError.atBytes b qPos .invalidProlog "XML declaration values must be quoted")
        let closeQ := Swar.scanByteSwar b (qPos + 1) bodyEnd quote
        if closeQ ≥ bodyEnd then
          .error (XmlError.atBytes b qPos .invalidProlog "unterminated quote in XML declaration")
        else
          let val := utf8ToString (b.extract (qPos + 1) closeQ)
          let nextPos := closeQ + 1
          parsePrologAttrsLoop fuel b nextPos bodyEnd (acc.push (key, val))
      else
        .ok acc
    else
      .ok acc

/-- Parse `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` at `pos`. -/
def parseXmlDecl (b : ByteArray) (pos stop : Nat) : Except XmlError (XmlProlog × Nat) := do
  let (bodyEnd, nextPos) ← scanPiEndLoop (stop - (pos + 5) + 1) b (pos + 5) stop pos
  let kvs ← parsePrologAttrsLoop (bodyEnd - (pos + 5) + 1) b (pos + 5) bodyEnd #[]
  let mut ver? : Option String := none
  let mut enc? : Option String := none
  let mut sa? : Option Bool := none
  for (k, v) in kvs do
    if k == "version" then
      if ver?.isSome then
        throw (XmlError.atBytes b pos .invalidProlog "duplicate 'version' in XML declaration")
      ver? := some v
    else if k == "encoding" then
      if enc?.isSome then
        throw (XmlError.atBytes b pos .invalidProlog "duplicate 'encoding' in XML declaration")
      enc? := some v
    else if k == "standalone" then
      if sa?.isSome then
        throw (XmlError.atBytes b pos .invalidProlog "duplicate 'standalone' in XML declaration")
      if v == "yes" then sa? := some true
      else if v == "no" then sa? := some false
      else throw (XmlError.atBytes b pos .invalidProlog "standalone must be 'yes' or 'no'")
    else
      throw (XmlError.atBytes b pos .invalidProlog s!"unexpected attribute '{k}' in XML declaration")
  match ver? with
  | none => .error (XmlError.atBytes b pos .invalidProlog "missing required 'version' in XML declaration")
  | some ver => .ok ({ version := ver, encoding := enc?, standalone := sa? }, nextPos)

/-- Skip a non-prolog processing instruction `<?target ...?>` starting at `pos`. -/
def skipPi (b : ByteArray) (pos stop : Nat) : Except XmlError Nat := do
  let (targetEnd, colon?) ← scanQName b (pos + 2) stop
  if colon?.isSome then
    .error (XmlError.atBytes b (pos + 2) .invalidName "PI target name must not contain ':'")
  let tLen := targetEnd - (pos + 2)
  if tLen == 3 &&
      asciiUpper (byteAt b (pos + 2)) == 0x58 &&
      asciiUpper (byteAt b (pos + 3)) == 0x4D &&
      asciiUpper (byteAt b (pos + 4)) == 0x4C then
    .error (XmlError.atBytes b pos .invalidProlog "'<?xml ...?>' declaration is only allowed at the very start of the document")
  let (_, nextPos) ← scanPiEndLoop (stop - targetEnd + 1) b targetEnd stop pos
  return nextPos

/-! ## Iterative Stack-Safe Document & Node Parser (`0 partial`, Heap `Array` Stack) -/

private structure OpenElemFrame where
  name : XmlName
  attrs : Array XmlAttr
  children : Array XmlNode
  openOffset : Nat
  deriving Inhabited

private def checkLegalXmlControlBytesLoop : Nat → ByteArray → Nat → UInt64 → Nat → Option Nat
  | 0, _, _, _, _ => none
  | fuel + 1, b, stop, mSp, pos =>
    if h8 : pos + 8 ≤ stop then
      if hb : stop ≤ b.size then
        let w := Swar.readWord64Fast b pos (by omega)
        if !Swar.hasByteLtMask w mSp then
          checkLegalXmlControlBytesLoop fuel b stop mSp (pos + 8)
        else
          let c := b[pos]'(by omega)
          if c < 0x20 && !isXmlSpace c then some pos
          else checkLegalXmlControlBytesLoop fuel b stop mSp (pos + 1)
      else none
    else if pos < stop then
      if hb : pos < b.size then
        let c := b[pos]
        if c < 0x20 && !isXmlSpace c then some pos
        else checkLegalXmlControlBytesLoop fuel b stop mSp (pos + 1)
      else none
    else none

/-- Check that raw bytes in `[start, stop)` contain no illegal XML 1.0 C0 control characters (`< 0x20` except `\t`, `\n`, `\r`). -/
def checkLegalXmlControlBytes (b : ByteArray) (start stop : Nat) : Option Nat :=
  let mSp := Swar.broadcastByte 0x20
  checkLegalXmlControlBytesLoop (stop - start) b stop mSp start

@[inline] private def pushChildToTop (stack : Array OpenElemFrame) (child : XmlNode) : Array OpenElemFrame :=
  let parent := (stack.getD (stack.size - 1) default)
  let stack0 := stack.pop
  stack0.push { parent with children := parent.children.push child }

private def parseDocLoop : Nat → ByteArray → Nat → Nat → Array OpenElemFrame → Option XmlNode →
    Except XmlError (Nat × Array OpenElemFrame × Option XmlNode)
  | 0, _, _, pos, stack, root? => .ok (pos, stack, root?)
  | fuel + 1, b, stop, pos, stack, root? =>
    if pos < stop then
      if stack.isEmpty then
        let pos := skipSpace b pos stop
        if pos < stop then
          if (byteAt b (pos)) != 0x3C then
            .error (XmlError.atBytes b pos .trailingContent "unexpected character data outside root element")
          else if pos + 1 ≥ stop then
            .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<' at end of input")
          else
            let c1 := (byteAt b (pos + 1))
            if c1 == 0x21 then
              match parseBangConstruct b pos stop with
              | .ok (.comment _ _ next) => parseDocLoop fuel b stop next stack root?
              | .ok (.cdata _ _ _) =>
                .error (XmlError.atBytes b pos .invalidCdata "'<![CDATA[...]]>' is only allowed inside an element")
              | .error e => .error e
            else if c1 == 0x3F then
              match skipPi b pos stop with
              | .ok next => parseDocLoop fuel b stop next stack root?
              | .error e => .error e
            else if c1 == 0x2F then
              .error (XmlError.atBytes b pos .mismatchedCloseTag "unexpected closing tag outside root element")
            else if root?.isSome then
              .error (XmlError.atBytes b pos .multipleRoots "multiple root elements are forbidden in an XML document")
            else
              match parseOpenOrSelfTag b pos stop with
              | .ok (elemName, attrs, selfClose, next) =>
                if selfClose then
                  parseDocLoop fuel b stop next stack (some (.element elemName attrs #[]))
                else
                  let stack' := stack.push { name := elemName, attrs, children := #[], openOffset := pos }
                  parseDocLoop fuel b stop next stack' root?
              | .error e => .error e
        else
          .ok (pos, stack, root?)
      else
        -- Inside an open element (`!stack.isEmpty`)
        if (byteAt b (pos)) == 0x3C then
          if pos + 1 ≥ stop then
            .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<' inside element")
          else
            let c1 := (byteAt b (pos + 1))
            if c1 == 0x2F then
              match parseCloseTag b pos stop with
              | .error e => .error e
              | .ok (closeName, next) =>
                let top := (stack.getD (stack.size - 1) default)
                let popped := stack.pop
                if top.name != closeName then
                  .error (XmlError.atBytes b pos .mismatchedCloseTag
                    s!"mismatched closing tag '</{closeName.qname}>' for '<{top.name.qname}>'")
                else
                  let completed := XmlNode.element top.name top.attrs top.children
                  if popped.isEmpty then
                    parseDocLoop fuel b stop next popped (some completed)
                  else
                    parseDocLoop fuel b stop next (pushChildToTop popped completed) root?
            else if c1 == 0x21 then
              match parseBangConstruct b pos stop with
              | .error e => .error e
              | .ok (.comment s e next) =>
                let commentNode := XmlNode.comment (utf8ToString (b.extract s e))
                parseDocLoop fuel b stop next (pushChildToTop stack commentNode) root?
              | .ok (.cdata s e next) =>
                let cdataNode := XmlNode.cdata (utf8ToString (b.extract s e))
                parseDocLoop fuel b stop next (pushChildToTop stack cdataNode) root?
            else if c1 == 0x3F then
              match skipPi b pos stop with
              | .error e => .error e
              | .ok next => parseDocLoop fuel b stop next stack root?
            else
              match parseOpenOrSelfTag b pos stop with
              | .error e => .error e
              | .ok (elemName, attrs, selfClose, next) =>
                if selfClose then
                  let childNode := XmlNode.element elemName attrs #[]
                  parseDocLoop fuel b stop next (pushChildToTop stack childNode) root?
                else
                  let stack' := stack.push { name := elemName, attrs, children := #[], openOffset := pos }
                  parseDocLoop fuel b stop next stack' root?
        else
          -- Scan full text run up to next '<' via 8-byte SWAR!
          let textEnd := Swar.scanByteSwar b pos stop 0x3C
          match unescapeSlice b pos textEnd with
          | .error e => .error e
          | .ok txt =>
            let next := if textEnd > pos then textEnd else pos + 1
            parseDocLoop fuel b stop next (pushChildToTop stack (.text txt)) root?
    else
      .ok (pos, stack, root?)

/-- Core iterative XML 1.0 + Namespaces parser over a `ByteArray`. -/
def parseDocumentBytes (b : ByteArray) : Except XmlError XmlDocument := do
  match Swar.validateUtf8Swar b with
  | some badOff =>
    throw (XmlError.atBytes b badOff .invalidUtf8 "invalid UTF-8 or NUL byte sequence")
  | none => pure ()
  match checkLegalXmlControlBytes b 0 b.size with
  | some badCtrl =>
    throw (XmlError.atBytes b badCtrl .invalidSyntax "illegal C0 control character in XML 1.0 input")
  | none => pure ()
  let stop := b.size
  -- Skip optional UTF-8 BOM (`EF BB BF`)
  let pos0 : Nat :=
    if stop ≥ 3 && (byteAt b (0)) == 0xEF && (byteAt b (1)) == 0xBB && (byteAt b (2)) == 0xBF then 3 else 0
  let (prolog?, pos1) ←
    if isXmlDeclAt b pos0 stop then do
      let (p, next) ← parseXmlDecl b pos0 stop
      pure (some p, next)
    else
      pure (none, pos0)
  let (posFinal, stack, root?) ← parseDocLoop (stop + 1) b stop pos1 #[] none
  if !stack.isEmpty then
    let unclosed := (stack.getD (stack.size - 1) default)
    throw (XmlError.atBytes b unclosed.openOffset .unclosedTag s!"unclosed element '<{unclosed.name.qname}>'")
  match root? with
  | none => throw (XmlError.atBytes b posFinal .missingRoot "XML document has no root element")
  | some root => return { prolog := prolog?, root }

end Parser

namespace Xml

/-- Parse a UTF-8 `ByteArray` into an `XmlDocument` (with strict DTD/XXE rejection). -/
@[inline] def parseBytes (b : ByteArray) : Except XmlError XmlDocument :=
  Parser.parseDocumentBytes b

/-- Parse an XML 1.0 + Namespaces `String` into an `XmlDocument` (with strict DTD/XXE rejection). -/
@[inline] def parse (s : String) : Except XmlError XmlDocument :=
  Parser.parseDocumentBytes s.toUTF8

/-- Parse an XML 1.0 + Namespaces fragment/element `String` into its root `XmlNode`. -/
def parseNode (s : String) : Except XmlError XmlNode := do
  let doc ← Parser.parseDocumentBytes s.toUTF8
  return doc.root

end Xml

end LakeportXml
