import LakeportXml.Monoid
import LakeportXml.Parser
/-!
# `LakeportXml.Tape` — Two-Stage Parallel SWAR/Monoid Structural Indexer, `XmlTape` & `XmlCursor`

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).

- Auto-dispatches single-threaded SWAR indexing for `< 65536` bytes and parallel `Task.spawn`
  2-pass monoid indexing for `≥ 65536` bytes.
- Exposes `XmlTape.indexParallel (b : ByteArray) (chunkSize : Nat := 65536)` for deterministic
  parity testing across arbitrary micro-chunks (e.g. 19-byte chunks slicing mid-tag/comment/CDATA).
- Packed 2-word `UInt64` records store $O(1)$ subtree jump indices (`simdjson`-style tape navigation).
-/
namespace LakeportXml

/-- Tag kind encoded in the top 4 bits (`bits 60..63`) of word 0 of each 2-word `XmlTape` record. -/
inductive XmlTapeKind where
  | openElem      -- 1
  | closeElem     -- 2
  | selfCloseElem -- 3
  | attr          -- 4
  | text          -- 5
  | cdata         -- 6
  | comment       -- 7
  | pi            -- 8
  deriving Repr, DecidableEq, BEq, Inhabited

/-- Flat zero-copy structural tape over `source : ByteArray`. Each record is two `UInt64` words. -/
structure XmlTape where
  source  : ByteArray
  records : Array UInt64
  prolog  : Option XmlProlog := none
  rootIdx : Nat := 0
  deriving DecidableEq, BEq, Inhabited

instance : Repr XmlTape where
  reprPrec t _ :=
    s!"XmlTape(bytes := {t.source.size}, records := {t.records.size / 2}, rootIdx := {t.rootIdx})"

namespace TapeBits

/-- `0xFFFFFFFF` constructed via 16-bit shifts (no literal `≥ 2^31` for `wasm32` unboxed codegen). -/
@[inline] def mask32 : UInt64 := ((0xFFFF : UInt64) <<< 16) ||| (0xFFFF : UInt64)

/-- `0x0FFFFFFF` constructed via 16-bit shifts. -/
@[inline] def mask28 : UInt64 := ((0x0FFF : UInt64) <<< 16) ||| (0xFFFF : UInt64)

@[inline] def packW0 (kind : UInt64) (aux28 : Nat) (off32 : Nat) : UInt64 :=
  (kind <<< 60) ||| ((aux28.toUInt64 &&& mask28) <<< 32) ||| (off32.toUInt64 &&& mask32)

@[inline] def packW1 (hi32 : Nat) (lo32 : Nat) : UInt64 :=
  ((hi32.toUInt64 &&& mask32) <<< 32) ||| (lo32.toUInt64 &&& mask32)

@[inline] def unpackKindCode (w0 : UInt64) : UInt64 :=
  w0 >>> 60

@[inline] def unpackAux28 (w0 : UInt64) : Nat :=
  ((w0 >>> 32) &&& mask28).toNat

@[inline] def unpackLo32 (w : UInt64) : Nat :=
  (w &&& mask32).toNat

@[inline] def unpackHi32 (w : UInt64) : Nat :=
  ((w >>> 32) &&& mask32).toNat

@[inline] def decodeKind? (w0 : UInt64) : Option XmlTapeKind :=
  let k := unpackKindCode w0
  if k == 1 then some .openElem
  else if k == 2 then some .closeElem
  else if k == 3 then some .selfCloseElem
  else if k == 4 then some .attr
  else if k == 5 then some .text
  else if k == 6 then some .cdata
  else if k == 7 then some .comment
  else if k == 8 then some .pi
  else none

end TapeBits

namespace XmlTape

/-- Number of logical 2-word records in `tape`. -/
@[inline] def size (tape : XmlTape) : Nat :=
  tape.records.size / 2

/-! ## Zero-Copy Attribute & Entity Validation Scanners for Tape Indexing -/

private def sliceEqLoop : Nat → ByteArray → Nat → Nat → Nat → Bool
  | 0, _, _, _, _ => true
  | fuel + 1, b, s1, s2, i =>
    if (byteAt b (s1 + i)) != (byteAt b (s2 + i)) then false
    else sliceEqLoop fuel b s1 s2 (i + 1)

private def sliceEq (b : ByteArray) (s1 e1 s2 e2 : Nat) : Bool :=
  let len1 := e1 - s1
  let len2 := e2 - s2
  if len1 != len2 then false
  else sliceEqLoop len1 b s1 s2 0

private def hasDuplicateRawAttrLoop : Nat → ByteArray → Array (Nat × Nat) → Nat → Nat → Nat → Bool
  | 0, _, _, _, _, _ => false
  | fuel + 1, b, spans, ns, ne, i =>
    if h : i < spans.size then
      let (s0, e0) := spans[i]
      if sliceEq b s0 e0 ns ne then true
      else hasDuplicateRawAttrLoop fuel b spans ns ne (i + 1)
    else
      false

@[inline] private def hasDuplicateRawAttr (b : ByteArray) (spans : Array (Nat × Nat)) (ns ne : Nat) : Bool :=
  hasDuplicateRawAttrLoop spans.size b spans ns ne 0

/-- Validate entity syntax in `b[start..stop]` without allocating a `String` when clean. -/
private def validateEntitiesSlice (b : ByteArray) (start stop : Nat) : Except XmlError Unit :=
  let firstAmp := Swar.scanByteSwar b start stop 0x26
  if firstAmp ≥ stop then
    .ok ()
  else do
    let _ ← Parser.unescapeSlice b start stop
    .ok ()

private def indexAttrsLoop : Nat → ByteArray → Nat → Nat → Array (Nat × Nat) → Array UInt64 →
    Except XmlError (Array UInt64 × Nat × Bool × Nat)
  | 0, b, pos, _, _, _ =>
    .error (XmlError.atBytes b pos .unexpectedEof "unterminated start tag")
  | fuel + 1, b, pos, stop, seen, recs =>
    if pos < stop then
      let p := Parser.skipSpace b pos stop
      if p < stop then
        if hb : p < b.size then
          let c := b[p]
          if c == 0x3E then
            .ok (recs, seen.size, false, p + 1)
          else if c == 0x2F then
            if p + 1 < stop && p + 1 < b.size && (byteAt b (p + 1)) == 0x3E then
              .ok (recs, seen.size, true, p + 2)
            else if p + 1 ≥ stop then
              .error (XmlError.atBytes b p .unexpectedEof "unterminated self-closing tag '/>'")
            else
              .error (XmlError.atBytes b p .invalidSyntax "expected '>' after '/' in self-closing tag")
          else do
            if p == pos && seen.size > 0 then
              .error (XmlError.atBytes b p .invalidSyntax "whitespace required between XML attributes")
            let (nameEnd, _) ← Parser.scanQName b p stop
            if hasDuplicateRawAttr b seen p nameEnd then
              let aname := utf8ToString (b.extract p nameEnd)
              .error (XmlError.atBytes b p .duplicateAttribute s!"duplicate attribute '{aname}'")
            let eqPos := Parser.skipSpace b nameEnd stop
            if eqPos ≥ stop || eqPos ≥ b.size || (byteAt b (eqPos)) != 0x3D then
              let k := if eqPos ≥ stop then XmlErrorKind.unexpectedEof else .invalidSyntax
              .error (XmlError.atBytes b eqPos k "expected '=' after attribute name")
            let qPos := Parser.skipSpace b (eqPos + 1) stop
            if qPos ≥ stop || qPos ≥ b.size then
              .error (XmlError.atBytes b qPos .unexpectedEof "expected quoted attribute value")
            let quote := (byteAt b (qPos))
            if quote != 0x22 && quote != 0x27 then
              .error (XmlError.atBytes b qPos .invalidSyntax "attribute value must be quoted")
            let valStart := qPos + 1
            let closeQ := Swar.scanByteSwar b valStart stop quote
            if closeQ ≥ stop then
              .error (XmlError.atBytes b qPos .unexpectedEof "unterminated attribute value")
            let ltInVal := Swar.scanByteSwar b valStart closeQ 0x3C
            if ltInVal < closeQ then
              .error (XmlError.atBytes b ltInVal .invalidSyntax "raw '<' is forbidden inside XML attribute values")
            validateEntitiesSlice b valStart closeQ
            let w0 := TapeBits.packW0 4 (nameEnd - p) p
            let w1 := TapeBits.packW1 (closeQ - valStart) valStart
            let recs' := (recs.push w0).push w1
            let nextPos := closeQ + 1
            indexAttrsLoop fuel b nextPos stop (seen.push (p, nameEnd)) recs'
        else
          .error (XmlError.atBytes b p .unexpectedEof "unterminated start tag")
      else
        .error (XmlError.atBytes b p .unexpectedEof "unterminated start tag")
    else
      .error (XmlError.atBytes b pos .unexpectedEof "unterminated start tag")

private def indexOpenOrSelfAt (b : ByteArray) (pos stop : Nat) (recs : Array UInt64) :
    Except XmlError (Array UInt64 × Nat × Nat × Bool × Nat) := do
  let nameStart := pos + 1
  let (nameEnd, _) ← Parser.scanQName b nameStart stop
  let nameLen := nameEnd - nameStart
  if nameEnd < stop && nameEnd < b.size then
    let c := (byteAt b (nameEnd))
    if c == 0x3E then
      let elemIdx := recs.size / 2
      let w0 := TapeBits.packW0 1 nameLen nameStart
      let w1 := TapeBits.packW1 0 (nameEnd + 1)
      return ((recs.push w0).push w1, elemIdx, 0, false, nameEnd + 1)
    else if c == 0x2F then
      if nameEnd + 1 < stop && nameEnd + 1 < b.size && (byteAt b (nameEnd + 1)) == 0x3E then
        let elemIdx := recs.size / 2
        let w0 := TapeBits.packW0 3 nameLen nameStart
        let w1 := TapeBits.packW1 (elemIdx + 1) (nameEnd + 2)
        return ((recs.push w0).push w1, elemIdx, 0, true, nameEnd + 2)
      else if nameEnd + 1 ≥ stop then
        .error (XmlError.atBytes b nameEnd .unexpectedEof "unterminated '/>'")
      else
        .error (XmlError.atBytes b nameEnd .invalidSyntax "expected '>' after '/'")
    else if !Parser.isXmlSpace c then
      .error (XmlError.atBytes b nameEnd .invalidName "unexpected character after element name")
    else do
      let elemIdx := recs.size / 2
      let recsWithPlaceholder := (recs.push 0).push 0
      let (recsAfterAttrs, numAttrs, selfClose, nextPos) ←
        indexAttrsLoop (stop - nameEnd + 1) b nameEnd stop #[] recsWithPlaceholder
      if selfClose then
        let w0 := TapeBits.packW0 3 nameLen nameStart
        let w1 := TapeBits.packW1 (elemIdx + 1 + numAttrs) nextPos
        let patched := (recsAfterAttrs.setIfInBounds (2 * elemIdx) w0).setIfInBounds (2 * elemIdx + 1) w1
        return (patched, elemIdx, numAttrs, true, nextPos)
      else
        let w0 := TapeBits.packW0 1 nameLen nameStart
        let w1 := TapeBits.packW1 0 nextPos
        let patched := (recsAfterAttrs.setIfInBounds (2 * elemIdx) w0).setIfInBounds (2 * elemIdx + 1) w1
        return (patched, elemIdx, numAttrs, false, nextPos)
  else
    .error (XmlError.atBytes b pos .unexpectedEof "unterminated opening tag")

private def indexCloseAt (b : ByteArray) (pos stop : Nat) :
    Except XmlError (Nat × Nat × Nat) := do
  let nameStart := pos + 2
  let (nameEnd, _) ← Parser.scanQName b nameStart stop
  let p := Parser.skipSpace b nameEnd stop
  if p < stop && p < b.size && (byteAt b (p)) == 0x3E then
    return (nameStart, nameEnd - nameStart, p + 1)
  else if p ≥ stop then
    .error (XmlError.atBytes b pos .unexpectedEof "unterminated closing tag")
  else
    .error (XmlError.atBytes b p .invalidSyntax "expected '>' in closing tag")

private def isAllXmlWhitespace (b : ByteArray) (start stop : Nat) : Option Nat :=
  let p := Parser.skipSpace b start stop
  if p ≥ stop then none else some p

/-! ## Stage-1 Single-Threaded SWAR Tape Indexer -/

private structure SeqOpenEntry where
  recIdx : Nat
  nameStart : Nat
  nameLen : Nat
  openOffset : Nat
  deriving Inhabited

private def indexSeqLoop : Nat → ByteArray → Nat → Nat → Array UInt64 → Array SeqOpenEntry → Option Nat →
    Except XmlError (Nat × Array UInt64 × Array SeqOpenEntry × Option Nat)
  | 0, _, _, pos, recs, stack, rootIdx? => .ok (pos, recs, stack, rootIdx?)
  | fuel + 1, b, stop, pos, recs, stack, rootIdx? =>
    if pos < stop then
      if stack.isEmpty then
        let pos := Parser.skipSpace b pos stop
        if pos < stop then
          if (byteAt b (pos)) != 0x3C then
            .error (XmlError.atBytes b pos .trailingContent "unexpected character data outside root element")
          else if pos + 1 ≥ stop then
            .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<' at end of input")
          else
            let c1 := (byteAt b (pos + 1))
            if c1 == 0x21 then
              match Parser.parseBangConstruct b pos stop with
              | .ok (.comment _ _ next) => indexSeqLoop fuel b stop next recs stack rootIdx?
              | .ok (.cdata _ _ _) =>
                .error (XmlError.atBytes b pos .invalidCdata "'<![CDATA[...]]>' is only allowed inside an element")
              | .error e => .error e
            else if c1 == 0x3F then
              match Parser.skipPi b pos stop with
              | .ok next => indexSeqLoop fuel b stop next recs stack rootIdx?
              | .error e => .error e
            else if c1 == 0x2F then
              .error (XmlError.atBytes b pos .mismatchedCloseTag "unexpected closing tag outside root element")
            else if rootIdx?.isSome then
              .error (XmlError.atBytes b pos .multipleRoots "multiple root elements are forbidden")
            else
              match indexOpenOrSelfAt b pos stop recs with
              | .error e => .error e
              | .ok (recs', elemIdx, _, selfClose, next) =>
                let stack' :=
                  if !selfClose then
                    let w0 := recs'.getD (2 * elemIdx) 0
                    let ns := TapeBits.unpackLo32 w0
                    let nl := TapeBits.unpackAux28 w0
                    stack.push { recIdx := elemIdx, nameStart := ns, nameLen := nl, openOffset := pos }
                  else stack
                indexSeqLoop fuel b stop next recs' stack' (some elemIdx)
        else
          .ok (pos, recs, stack, rootIdx?)
      else
        if (byteAt b (pos)) == 0x3C then
          if pos + 1 ≥ stop then
            .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<' inside element")
          else
            let c1 := (byteAt b (pos + 1))
            if c1 == 0x2F then
              match indexCloseAt b pos stop with
              | .error e => .error e
              | .ok (cStart, cLen, next) =>
                let top := (stack.getD (stack.size - 1) default)
                if !sliceEq b top.nameStart (top.nameStart + top.nameLen) cStart (cStart + cLen) then
                  let openN := utf8ToString (b.extract top.nameStart (top.nameStart + top.nameLen))
                  let closeN := utf8ToString (b.extract cStart (cStart + cLen))
                  .error (XmlError.atBytes b pos .mismatchedCloseTag
                    s!"mismatched closing tag '</{closeN}>' for '<{openN}>'")
                else
                  let closeIdx := recs.size / 2
                  let cw0 := TapeBits.packW0 2 cLen cStart
                  let cw1 := TapeBits.packW1 top.recIdx next
                  let recs1 := (recs.push cw0).push cw1
                  let openW1Old := (recs1.getD (2 * top.recIdx + 1) default)
                  let openTagEnd := TapeBits.unpackLo32 openW1Old
                  let recs2 := recs1.setIfInBounds (2 * top.recIdx + 1) (TapeBits.packW1 (closeIdx + 1) openTagEnd)
                  indexSeqLoop fuel b stop next recs2 stack.pop rootIdx?
            else if c1 == 0x21 then
              match Parser.parseBangConstruct b pos stop with
              | .error e => .error e
              | .ok (.comment s e next) =>
                let recs' := (recs.push (TapeBits.packW0 7 0 s)).push (e.toUInt64 &&& TapeBits.mask32)
                indexSeqLoop fuel b stop next recs' stack rootIdx?
              | .ok (.cdata s e next) =>
                let recs' := (recs.push (TapeBits.packW0 6 0 s)).push (e.toUInt64 &&& TapeBits.mask32)
                indexSeqLoop fuel b stop next recs' stack rootIdx?
            else if c1 == 0x3F then
              match Parser.skipPi b pos stop with
              | .error e => .error e
              | .ok next => indexSeqLoop fuel b stop next recs stack rootIdx?
            else
              match indexOpenOrSelfAt b pos stop recs with
              | .error e => .error e
              | .ok (recs', elemIdx, _, selfClose, next) =>
                let stack' :=
                  if !selfClose then
                    let w0 := recs'.getD (2 * elemIdx) 0
                    let ns := TapeBits.unpackLo32 w0
                    let nl := TapeBits.unpackAux28 w0
                    stack.push { recIdx := elemIdx, nameStart := ns, nameLen := nl, openOffset := pos }
                  else stack
                indexSeqLoop fuel b stop next recs' stack' rootIdx?
        else
          let textEnd := Swar.scanByteSwar b pos stop 0x3C
          match validateEntitiesSlice b pos textEnd with
          | .error e => .error e
          | .ok () =>
            let recs' := (recs.push (TapeBits.packW0 5 0 pos)).push (textEnd.toUInt64 &&& TapeBits.mask32)
            let next := if textEnd > pos then textEnd else pos + 1
            indexSeqLoop fuel b stop next recs' stack rootIdx?
    else
      .ok (pos, recs, stack, rootIdx?)

/-- Index `b` into an `XmlTape` on a single thread using 64-bit SWAR scanners. -/
def indexSequential (b : ByteArray) : Except XmlError XmlTape := do
  match Swar.validateUtf8Swar b with
  | some badOff => throw (XmlError.atBytes b badOff .invalidUtf8 "invalid UTF-8 or NUL byte sequence")
  | none => pure ()
  match Parser.checkLegalXmlControlBytes b 0 b.size with
  | some badCtrl => throw (XmlError.atBytes b badCtrl .invalidSyntax "illegal C0 control character in XML 1.0 input")
  | none => pure ()
  let stop := b.size
  let pos0 : Nat :=
    if stop ≥ 3 && (byteAt b (0)) == 0xEF && (byteAt b (1)) == 0xBB && (byteAt b (2)) == 0xBF then 3 else 0
  let (prolog?, pos1) ←
    if Parser.isXmlDeclAt b pos0 stop then do
      let (p, next) ← Parser.parseXmlDecl b pos0 stop
      pure (some p, next)
    else
      pure (none, pos0)
  let initRecs : Array UInt64 := Array.emptyWithCapacity (stop / 8 + 16)
  let (posFinal, recs, stack, rootIdx?) ← indexSeqLoop (stop + 1) b stop pos1 initRecs #[] none
  if !stack.isEmpty then
    let unclosed := (stack.getD (stack.size - 1) default)
    let nm := utf8ToString (b.extract unclosed.nameStart (unclosed.nameStart + unclosed.nameLen))
    throw (XmlError.atBytes b unclosed.openOffset .unclosedTag s!"unclosed element '<{nm}>'")
  match rootIdx? with
  | none => throw (XmlError.atBytes b posFinal .missingRoot "XML document has no root element")
  | some rIdx => return { source := b, records := recs, prolog := prolog?, rootIdx := rIdx }

/-! ## Stage-2 Parallel 2-Pass Monoid + `Task.spawn` Tape Indexer -/

private def advanceUntilContentLoop : Nat → ByteArray → Nat → Nat → XmlLexState → Nat
  | 0, _, pos, _, _ => pos
  | fuel + 1, b, pos, stop, s =>
    if pos < stop then
      if hb : pos < b.size then
        match s with
        | .content => pos
        | .attrDQ =>
          let hit := Swar.scanByteSwar b pos stop 0x22
          if hit < stop && hit ≥ pos then advanceUntilContentLoop fuel b (hit + 1) stop .inTag
          else stop
        | .attrSQ =>
          let hit := Swar.scanByteSwar b pos stop 0x27
          if hit < stop && hit ≥ pos then advanceUntilContentLoop fuel b (hit + 1) stop .inTag
          else stop
        | .pi =>
          let hit := Swar.scanByteSwar b pos stop 0x3F
          if hit < stop && hit ≥ pos then advanceUntilContentLoop fuel b (hit + 1) stop .piQ
          else stop
        | .comment =>
          let hit := Swar.scanByteSwar b pos stop 0x2D
          if hit < stop && hit ≥ pos then advanceUntilContentLoop fuel b (hit + 1) stop .commentDash1
          else stop
        | .cdata =>
          let hit := Swar.scanByteSwar b pos stop 0x5D
          if hit < stop && hit ≥ pos then advanceUntilContentLoop fuel b (hit + 1) stop .cdataBracket1
          else stop
        | .decl =>
          let hit := Swar.scanByteSwar b pos stop 0x3E
          if hit < stop && hit ≥ pos then hit + 1
          else stop
        | _ =>
          let s' := xmlLexStep s b[pos]
          if s' == .content then pos + 1
          else advanceUntilContentLoop fuel b (pos + 1) stop s'
      else
        pos
    else
      pos

/-- Advance from `pos` in non-`.content` state `s` until the first byte returning to `.content`. -/
@[inline] private def advanceUntilContent (b : ByteArray) (pos stop : Nat) (s : XmlLexState) : Nat :=
  advanceUntilContentLoop (stop - pos) b pos stop s

private structure ChunkTapeResult where
  records : Array UInt64
  openOffsets : Array (Nat × Nat) -- (localRecIdx, sourceByteOffsetOfLt)
  stackSummary : TagStackSummary

private def indexChunkLoop : Nat → ByteArray → Nat → Nat → Nat →
    Array UInt64 → Array (Nat × Nat) → TagStackSummary →
    Except XmlError ChunkTapeResult
  | 0, _, _, _, _, recs, opens, stackSum =>
    .ok { records := recs, openOffsets := opens, stackSummary := stackSum }
  | fuel + 1, b, cEnd, fullStop, pos, recs, opens, stackSum =>
    if pos < cEnd && pos < fullStop then
      if (byteAt b (pos)) == 0x3C then
        if pos + 1 ≥ fullStop then
          .error (XmlError.atBytes b pos .unexpectedEof "unterminated '<' at end of input")
        else
          let c1 := (byteAt b (pos + 1))
          if c1 == 0x2F then
            match indexCloseAt b pos fullStop with
            | .error e => .error e
            | .ok (cStartOff, cLen, next) =>
              let cw0 := TapeBits.packW0 2 cLen cStartOff
              let cw1 := TapeBits.packW1 pos next
              let recs' := (recs.push cw0).push cw1
              let stackSum' := stackSum.combine (TagStackSummary.ofEvent .closeTag)
              indexChunkLoop fuel b cEnd fullStop next recs' opens stackSum'
          else if c1 == 0x21 then
            match Parser.parseBangConstruct b pos fullStop with
            | .error e => .error e
            | .ok (.comment s e next) =>
              let recs' := (recs.push (TapeBits.packW0 7 0 s)).push (TapeBits.packW1 pos e)
              indexChunkLoop fuel b cEnd fullStop next recs' opens stackSum
            | .ok (.cdata s e next) =>
              let recs' := (recs.push (TapeBits.packW0 6 0 s)).push (TapeBits.packW1 pos e)
              indexChunkLoop fuel b cEnd fullStop next recs' opens stackSum
          else if c1 == 0x3F then
            match Parser.skipPi b pos fullStop with
            | .error e => .error e
            | .ok next => indexChunkLoop fuel b cEnd fullStop next recs opens stackSum
          else
            match indexOpenOrSelfAt b pos fullStop recs with
            | .error e => .error e
            | .ok (recs', localElemIdx, _, selfClose, next) =>
              if selfClose then
                let stackSum' := stackSum.combine (TagStackSummary.ofEvent .selfCloseTag)
                indexChunkLoop fuel b cEnd fullStop next recs' opens stackSum'
              else
                let opens' := opens.push (localElemIdx, pos)
                let stackSum' := stackSum.combine (TagStackSummary.ofEvent .openTag)
                indexChunkLoop fuel b cEnd fullStop next recs' opens' stackSum'
      else
        let textEnd := Swar.scanByteSwar b pos fullStop 0x3C
        match validateEntitiesSlice b pos textEnd with
        | .error e => .error e
        | .ok () =>
          let recs' := (recs.push (TapeBits.packW0 5 0 pos)).push (textEnd.toUInt64 &&& TapeBits.mask32)
          let next := if textEnd > pos then textEnd else pos + 1
          indexChunkLoop fuel b cEnd fullStop next recs' opens stackSum
    else
      .ok { records := recs, openOffsets := opens, stackSummary := stackSum }

/--
Pass-2 per-chunk worker: emits tape records for all XML constructs whose opening byte offset
falls in `[cStart, cEnd)`, reading past `cEnd` into `b` whenever a single construct straddles `cEnd`.
-/
private def indexChunkPass2 (b : ByteArray) (bodyStart : Nat) (cb : ChunkLexBoundary) :
    Except XmlError ChunkTapeResult := do
  match cb.utf8Err? with
  | some badOff =>
    throw (XmlError.atBytes b badOff .invalidUtf8 "invalid UTF-8 or NUL byte sequence")
  | none => pure ()
  let cStart := cb.startOffset
  let cEnd := cb.endOffset
  match Parser.checkLegalXmlControlBytes b cStart cEnd with
  | some badCtrl =>
    throw (XmlError.atBytes b badCtrl .invalidSyntax "illegal C0 control character in XML 1.0 input")
  | none => pure ()
  let fullStop := b.size
  let syncPos : Nat :=
    if cStart ≥ cEnd then cEnd
    else if cb.entryState != .content then
      advanceUntilContent b cStart cEnd cb.entryState
    else if (byteAt b (cStart)) == 0x3C then
      cStart
    else if cStart == bodyStart || cb.prevPenultState != .content then
      cStart
    else
      Swar.scanByteSwar b cStart cEnd 0x3C
  let initRecs : Array UInt64 := Array.emptyWithCapacity ((cEnd - cStart) / 8 + 8)
  indexChunkLoop ((cEnd - cStart) + 1) b cEnd fullStop syncPos initRecs #[] TagStackSummary.empty

private def spawnPass1TasksLoop : Nat → ByteArray → Nat → Nat → Nat → Nat →
    Array (Task (Nat × Nat × XmlLexTrans × XmlLexTrans × Option Nat)) →
    Array (Task (Nat × Nat × XmlLexTrans × XmlLexTrans × Option Nat))
  | 0, _, _, _, _, _, ts => ts
  | fuel + 1, b, bodyStart, fullStop, step, k, ts =>
    let cStart := bodyStart + k * step
    let cEnd := if cStart + step ≤ fullStop then cStart + step else fullStop
    let t := Task.spawn fun () =>
      let endExt :=
        if cEnd < fullStop && ((byteAt b (cEnd)) &&& 0xC0) == 0x80 then
          if cEnd + 1 < fullStop && ((byteAt b (cEnd + 1)) &&& 0xC0) == 0x80 then
            if cEnd + 2 < fullStop && ((byteAt b (cEnd + 2)) &&& 0xC0) == 0x80 then cEnd + 3 else cEnd + 2
          else cEnd + 1
        else cEnd
      let utf8Err :=
        if k == 0 then
          Swar.validateUtf8RangeSwar b cStart endExt
        else
          let b1 := (byteAt b (cStart - 1))
          let skip :=
            if 0xC2 ≤ b1 && b1 ≤ 0xDF then 1
            else if 0xE0 ≤ b1 && b1 ≤ 0xEF then 2
            else if 0xF0 ≤ b1 && b1 ≤ 0xF4 then 3
            else if (b1 &&& 0xC0) == 0x80 && cStart ≥ bodyStart + 2 then
              let b2 := (byteAt b (cStart - 2))
              if 0xE0 ≤ b2 && b2 ≤ 0xEF then 1
              else if 0xF0 ≤ b2 && b2 ≤ 0xF4 then 2
              else if (b2 &&& 0xC0) == 0x80 && cStart ≥ bodyStart + 3 then
                let b3 := (byteAt b (cStart - 3))
                if 0xF0 ≤ b3 && b3 ≤ 0xF4 then 1 else 0
              else 0
            else 0
          if cStart + skip ≥ cEnd then none
          else Swar.validateUtf8RangeSwar b (cStart + skip) endExt
      if h : cStart < cEnd then
        if hb : cEnd ≤ b.size then
          let penult := xmlLexSummarizeBytes b cStart (cEnd - 1)
          let full := penult.comp (XmlLexTrans.ofByte (b[cEnd - 1]'(by omega)))
          (cStart, cEnd, penult, full, utf8Err)
        else
          (cStart, cEnd, XmlLexTrans.id, XmlLexTrans.id, utf8Err)
      else
        (cStart, cEnd, XmlLexTrans.id, XmlLexTrans.id, utf8Err)
    spawnPass1TasksLoop fuel b bodyStart fullStop step (k + 1) (ts.push t)

private def stitchChunkRecsLoop : Nat → ByteArray → ChunkTapeResult → Nat → Nat →
    Array UInt64 → Array SeqOpenEntry → Option Nat →
    Except XmlError (Array UInt64 × Array SeqOpenEntry × Option Nat)
  | 0, _, _, _, _, finalRecs, openStack, rootIdx? =>
    .ok (finalRecs, openStack, rootIdx?)
  | fuel + 1, b, cr, localIdx, openOffIdx, finalRecs, openStack, rootIdx? =>
    let w0 := (cr.records.getD (2 * localIdx) default)
    let w1 := (cr.records.getD (2 * localIdx + 1) default)
    let kindCode := TapeBits.unpackKindCode w0
    if kindCode == 1 then -- openElem
      let hasOff := openOffIdx < cr.openOffsets.size && ((cr.openOffsets.getD (openOffIdx) default)).1 == localIdx
      let openOff := if hasOff then ((cr.openOffsets.getD (openOffIdx) default)).2 else TapeBits.unpackLo32 w0
      let nextOpenOffIdx := if hasOff then openOffIdx + 1 else openOffIdx
      if openStack.isEmpty && rootIdx?.isSome then
        .error (XmlError.atBytes b openOff .multipleRoots "multiple root elements are forbidden")
      else
        let globalIdx := finalRecs.size / 2
        let rootIdx' := if openStack.isEmpty then some globalIdx else rootIdx?
        let ns := TapeBits.unpackLo32 w0
        let nl := TapeBits.unpackAux28 w0
        let openStack' := openStack.push { recIdx := globalIdx, nameStart := ns, nameLen := nl, openOffset := openOff }
        let finalRecs' := (finalRecs.push w0).push w1
        stitchChunkRecsLoop fuel b cr (localIdx + 1) nextOpenOffIdx finalRecs' openStack' rootIdx'
    else if kindCode == 3 then -- selfCloseElem
      let ns := TapeBits.unpackLo32 w0
      if openStack.isEmpty && rootIdx?.isSome then
        .error (XmlError.atBytes b (if ns > 0 then ns - 1 else ns) .multipleRoots "multiple root elements are forbidden")
      else
        let globalIdx := finalRecs.size / 2
        let rootIdx' := if openStack.isEmpty then some globalIdx else rootIdx?
        let localJump := TapeBits.unpackHi32 w1
        let tagEnd := TapeBits.unpackLo32 w1
        let globalJump := (localJump - localIdx) + globalIdx
        let finalRecs' := (finalRecs.push w0).push (TapeBits.packW1 globalJump tagEnd)
        stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx finalRecs' openStack rootIdx'
    else if kindCode == 2 then -- closeElem
      let closePos := TapeBits.unpackHi32 w1
      let tagEnd := TapeBits.unpackLo32 w1
      if openStack.isEmpty then
        .error (XmlError.atBytes b closePos .mismatchedCloseTag "unexpected closing tag outside root element")
      else
        let top := (openStack.getD (openStack.size - 1) default)
        let cs := TapeBits.unpackLo32 w0
        let cl := TapeBits.unpackAux28 w0
        if !sliceEq b top.nameStart (top.nameStart + top.nameLen) cs (cs + cl) then
          let openN := utf8ToString (b.extract top.nameStart (top.nameStart + top.nameLen))
          let closeN := utf8ToString (b.extract cs (cs + cl))
          .error (XmlError.atBytes b closePos .mismatchedCloseTag
            s!"mismatched closing tag '</{closeN}>' for '<{openN}>'")
        else
          let globalCloseIdx := finalRecs.size / 2
          let finalRecs1 := (finalRecs.push w0).push (TapeBits.packW1 top.recIdx tagEnd)
          let openW1Old := (finalRecs1.getD (2 * top.recIdx + 1) default)
          let openTagEnd := TapeBits.unpackLo32 openW1Old
          let finalRecs2 := finalRecs1.setIfInBounds (2 * top.recIdx + 1) (TapeBits.packW1 (globalCloseIdx + 1) openTagEnd)
          stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx finalRecs2 openStack.pop rootIdx?
    else if kindCode == 4 then -- attr
      stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx ((finalRecs.push w0).push w1) openStack rootIdx?
    else if kindCode == 5 then -- text
      let s := TapeBits.unpackLo32 w0
      let e := TapeBits.unpackLo32 w1
      if openStack.isEmpty then
        match isAllXmlWhitespace b s e with
        | none => stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx finalRecs openStack rootIdx?
        | some badPos =>
          .error (XmlError.atBytes b badPos .trailingContent "unexpected character data outside root element")
      else
        stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx ((finalRecs.push w0).push w1) openStack rootIdx?
    else if kindCode == 6 then -- cdata
      let cdataOpenPos := TapeBits.unpackHi32 w1
      let e := TapeBits.unpackLo32 w1
      if openStack.isEmpty then
        .error (XmlError.atBytes b cdataOpenPos .invalidCdata "'<![CDATA[...]]>' is only allowed inside an element")
      else
        let finalRecs' := (finalRecs.push w0).push (e.toUInt64 &&& TapeBits.mask32)
        stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx finalRecs' openStack rootIdx?
    else if kindCode == 7 then -- comment
      let e := TapeBits.unpackLo32 w1
      let finalRecs' :=
        if !openStack.isEmpty then (finalRecs.push w0).push (e.toUInt64 &&& TapeBits.mask32)
        else finalRecs
      stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx finalRecs' openStack rootIdx?
    else
      stitchChunkRecsLoop fuel b cr (localIdx + 1) openOffIdx ((finalRecs.push w0).push w1) openStack rootIdx?

/--
Two-pass parallel `Task.spawn` structural indexer using `XmlLexTrans` + `TagStackSummary`.
Produces bit-identical tree/cursor semantics to `indexSequential` for ANY `chunkSize ≥ 1`.
-/
def indexParallel (b : ByteArray) (chunkSize : Nat := 65536) : Except XmlError XmlTape := do
  let step := if chunkSize == 0 then 65536 else chunkSize
  let fullStop := b.size
  let bodyStart0 : Nat :=
    if fullStop ≥ 3 && (byteAt b (0)) == 0xEF && (byteAt b (1)) == 0xBB && (byteAt b (2)) == 0xBF then 3 else 0
  if bodyStart0 > 0 then
    match Swar.validateUtf8RangeSwar b 0 bodyStart0 with
    | some bad => throw (XmlError.atBytes b bad .invalidUtf8 "invalid UTF-8 header")
    | none => pure ()
  let (prolog?, bodyStart) ←
    if Parser.isXmlDeclAt b bodyStart0 fullStop then do
      match Swar.validateUtf8RangeSwar b bodyStart0 (if bodyStart0 + 256 ≤ fullStop then bodyStart0 + 256 else fullStop) with
      | some _ =>
        match Swar.validateUtf8Swar b with
        | some bad => throw (XmlError.atBytes b bad .invalidUtf8 "invalid UTF-8 byte sequence")
        | none => pure ()
      | none => pure ()
      let (p, next) ← Parser.parseXmlDecl b bodyStart0 fullStop
      pure (some p, next)
    else
      pure (none, bodyStart0)

  let bodyLen := fullStop - bodyStart
  if bodyLen == 0 then
    throw (XmlError.atBytes b bodyStart .missingRoot "XML document has no root element")
  let numChunks := (bodyLen + step - 1) / step

  -- Pass 1 (Parallel `Task.spawn`): compute `XmlLexTrans` + UTF-8 check per chunk in `[bodyStart, fullStop)`
  let pass1Tasks :=
    spawnPass1TasksLoop numChunks b bodyStart fullStop step 0 (Array.emptyWithCapacity numChunks)

  let boundaries : Array ChunkLexBoundary := Id.run do
    let mut bs := Array.emptyWithCapacity numChunks
    let mut curState : XmlLexState := .content
    let mut prevPenult : XmlLexState := .ltSeen
    for t in pass1Tasks do
      let (cStart, cEnd, penult, full, utf8Err) := t.get
      bs := bs.push {
        startOffset := cStart
        endOffset := cEnd
        entryState := curState
        prevPenultState := prevPenult
        utf8Err? := utf8Err
      }
      prevPenult := penult.eval curState
      curState := full.eval curState
    return bs

  -- Pass 2 (Parallel `Task.spawn`): tokenize & validate every chunk concurrently
  let pass2Tasks : Array (Task (Except XmlError ChunkTapeResult)) := Id.run do
    let mut ts := Array.emptyWithCapacity boundaries.size
    for cb in boundaries do
      ts := ts.push (Task.spawn fun () => indexChunkPass2 b bodyStart cb)
    return ts

  let mut chunkResults : Array ChunkTapeResult := Array.emptyWithCapacity pass2Tasks.size
  let mut totalWords : Nat := 0
  let mut combinedStack := TagStackSummary.empty
  for t in pass2Tasks do
    let r ← t.get
    totalWords := totalWords + r.records.size
    combinedStack := combinedStack.combine r.stackSummary
    chunkResults := chunkResults.push r

  -- Stitch chunk record arrays & verify global element nesting, matched tag names, and single root
  let mut finalRecs : Array UInt64 := Array.emptyWithCapacity totalWords
  let mut openStack : Array SeqOpenEntry := #[]
  let mut rootIdx? : Option Nat := none

  for cr in chunkResults do
    let numLocalRecs := cr.records.size / 2
    let (fr', os', ri') ← stitchChunkRecsLoop numLocalRecs b cr 0 0 finalRecs openStack rootIdx?
    finalRecs := fr'
    openStack := os'
    rootIdx? := ri'

  if !openStack.isEmpty || combinedStack != TagStackSummary.empty then
    if !openStack.isEmpty then
      let unclosed := (openStack.getD (openStack.size - 1) default)
      let nm := utf8ToString (b.extract unclosed.nameStart (unclosed.nameStart + unclosed.nameLen))
      throw (XmlError.atBytes b unclosed.openOffset .unclosedTag s!"unclosed element '<{nm}>'")
    else
      throw (XmlError.atBytes b fullStop .unclosedTag "unbalanced element nesting")

  match rootIdx? with
  | none => throw (XmlError.atBytes b bodyStart .missingRoot "XML document has no root element")
  | some rIdx => return { source := b, records := finalRecs, prolog := prolog?, rootIdx := rIdx }

/--
Index a UTF-8 XML `ByteArray` into a zero-copy `XmlTape`.
Auto-dispatches single-threaded SWAR (`< 65536` bytes) and parallel `Task.spawn` 2-pass monoid
indexing (`≥ 65536` bytes).
-/
def index (b : ByteArray) : Except XmlError XmlTape :=
  if b.size < 65536 then
    indexSequential b
  else
    let targetChunk := if b.size / 8 ≥ 65536 then b.size / 8 else 65536
    indexParallel b targetChunk

/-! ## Materialization from `XmlTape` to `XmlDocument` -/

private def readTapeOpenAttrsLoop : Nat → XmlTape → Nat → Nat → Array XmlAttr →
    Except XmlError (Array XmlAttr × Nat)
  | 0, _, _, cur, acc => .ok (acc, cur)
  | fuel + 1, tape, total, cur, acc =>
    if cur < total then
      let aw0 := (tape.records.getD (2 * cur) default)
      if TapeBits.unpackKindCode aw0 == 4 then do
        let aw1 := (tape.records.getD (2 * cur + 1) default)
        let ans := TapeBits.unpackLo32 aw0
        let anl := TapeBits.unpackAux28 aw0
        let vs := TapeBits.unpackLo32 aw1
        let vl := TapeBits.unpackHi32 aw1
        let aname := XmlName.parse (utf8ToString (tape.source.extract ans (ans + anl)))
        let aval ← Parser.unescapeSlice tape.source vs (vs + vl)
        readTapeOpenAttrsLoop fuel tape total (cur + 1) (acc.push { name := aname, value := aval })
      else
        .ok (acc, cur)
    else
      .ok (acc, cur)

private def readTapeRangeAttrsLoop : Nat → XmlTape → Nat → Array XmlAttr → Except XmlError (Array XmlAttr)
  | 0, _, _, acc => .ok acc
  | fuel + 1, tape, cur, acc => do
    let aw0 := (tape.records.getD (2 * cur) default)
    let aw1 := (tape.records.getD (2 * cur + 1) default)
    let ans := TapeBits.unpackLo32 aw0
    let anl := TapeBits.unpackAux28 aw0
    let vs := TapeBits.unpackLo32 aw1
    let vl := TapeBits.unpackHi32 aw1
    let aname := XmlName.parse (utf8ToString (tape.source.extract ans (ans + anl)))
    let aval ← Parser.unescapeSlice tape.source vs (vs + vl)
    readTapeRangeAttrsLoop fuel tape (cur + 1) (acc.push { name := aname, value := aval })

private def toDocumentLoop : Nat → XmlTape → Nat → Nat →
    Array (XmlName × Array XmlAttr × Array XmlNode) → Option XmlNode →
    Except XmlError (Option XmlNode)
  | 0, _, _, _, _, root? => .ok root?
  | fuel + 1, tape, total, idx, stack, root? =>
    if idx < total && root?.isNone then
      let b := tape.source
      let w0 := (tape.records.getD (2 * idx) default)
      let w1 := (tape.records.getD (2 * idx + 1) default)
      match TapeBits.decodeKind? w0 with
      | some .openElem => do
        let ns := TapeBits.unpackLo32 w0
        let nl := TapeBits.unpackAux28 w0
        let name := XmlName.parse (utf8ToString (b.extract ns (ns + nl)))
        let (attrs, nextCur) ← readTapeOpenAttrsLoop (total - (idx + 1)) tape total (idx + 1) #[]
        toDocumentLoop fuel tape total nextCur (stack.push (name, attrs, #[])) root?
      | some .selfCloseElem => do
        let ns := TapeBits.unpackLo32 w0
        let nl := TapeBits.unpackAux28 w0
        let name := XmlName.parse (utf8ToString (b.extract ns (ns + nl)))
        let jumpIdx := TapeBits.unpackHi32 w1
        let attrStop := if jumpIdx ≤ total then jumpIdx else total
        let attrCnt := attrStop - (idx + 1)
        let attrs ← readTapeRangeAttrsLoop attrCnt tape (idx + 1) #[]
        let node := XmlNode.element name attrs #[]
        if stack.isEmpty then
          .ok (some node)
        else
          let topIdx := stack.size - 1
          let (pn, pa, pcs) := (stack.getD (topIdx) default)
          let stack' := stack.setIfInBounds topIdx (pn, pa, pcs.push node)
          toDocumentLoop fuel tape total jumpIdx stack' root?
      | some .closeElem =>
        let topIdx := stack.size - 1
        let (pn, pa, pcs) := (stack.getD (topIdx) default)
        let completed := XmlNode.element pn pa pcs
        let popped := stack.pop
        if popped.isEmpty then
          .ok (some completed)
        else
          let pIdx := popped.size - 1
          let (gn, ga, gcs) := (popped.getD (pIdx) default)
          let popped' := popped.setIfInBounds pIdx (gn, ga, gcs.push completed)
          toDocumentLoop fuel tape total (idx + 1) popped' root?
      | some .text => do
        let s := TapeBits.unpackLo32 w0
        let e := TapeBits.unpackLo32 w1
        let txt ← Parser.unescapeSlice b s e
        let topIdx := stack.size - 1
        let (pn, pa, pcs) := (stack.getD (topIdx) default)
        let stack' := stack.setIfInBounds topIdx (pn, pa, pcs.push (.text txt))
        toDocumentLoop fuel tape total (idx + 1) stack' root?
      | some .cdata =>
        let s := TapeBits.unpackLo32 w0
        let e := TapeBits.unpackLo32 w1
        let cd := utf8ToString (b.extract s e)
        let topIdx := stack.size - 1
        let (pn, pa, pcs) := (stack.getD (topIdx) default)
        let stack' := stack.setIfInBounds topIdx (pn, pa, pcs.push (.cdata cd))
        toDocumentLoop fuel tape total (idx + 1) stack' root?
      | some .comment =>
        let s := TapeBits.unpackLo32 w0
        let e := TapeBits.unpackLo32 w1
        let cm := utf8ToString (b.extract s e)
        let topIdx := stack.size - 1
        let (pn, pa, pcs) := (stack.getD (topIdx) default)
        let stack' := stack.setIfInBounds topIdx (pn, pa, pcs.push (.comment cm))
        toDocumentLoop fuel tape total (idx + 1) stack' root?
      | _ =>
        toDocumentLoop fuel tape total (idx + 1) stack root?
    else
      .ok root?

/-- Materialize a full `XmlDocument` from an `XmlTape` using an iterative heap-stack builder. -/
def toDocument (tape : XmlTape) : Except XmlError XmlDocument := do
  let total := tape.size
  if tape.rootIdx ≥ total then
    throw (XmlError.mkSimple .missingRoot "tape has no root record")
  let root? ← toDocumentLoop (total + 1) tape total tape.rootIdx #[] none
  match root? with
  | some r => return { prolog := tape.prolog, root := r }
  | none => throw (XmlError.mkSimple .missingRoot "incomplete tape root")

end XmlTape

/-! ## Zero-Copy `XmlCursor` Navigation over `XmlTape` -/

/-- Lightweight zero-copy cursor `(tape, idx)` pointing at a record in `XmlTape`. -/
structure XmlCursor where
  tape : XmlTape
  idx  : Nat
  deriving Repr, DecidableEq, BEq

namespace XmlTape

/-- Zero-copy cursor positioned at the root element of `tape`. -/
@[inline] def rootCursor (tape : XmlTape) : XmlCursor :=
  { tape, idx := tape.rootIdx }

/-- Alias for `rootCursor`. -/
@[inline] def cursor (tape : XmlTape) : XmlCursor :=
  tape.rootCursor

end XmlTape

namespace XmlCursor

/-- Record kind at the cursor, if `idx < tape.size`. -/
def kind? (c : XmlCursor) : Option XmlTapeKind :=
  if 2 * c.idx + 1 < c.tape.records.size then
    TapeBits.decodeKind? (c.tape.records.getD (2 * c.idx) default)
  else
    none

/-- Qualified tag name (`"ns:tag"` or `"tag"`) if cursor points at an element. -/
def tag? (c : XmlCursor) : Option String :=
  if 2 * c.idx + 1 < c.tape.records.size then
    let w0 := (c.tape.records.getD (2 * c.idx) default)
    let k := TapeBits.unpackKindCode w0
    if k == 1 || k == 3 then
      let ns := TapeBits.unpackLo32 w0
      let nl := TapeBits.unpackAux28 w0
      some (utf8ToString (c.tape.source.extract ns (ns + nl)))
    else
      none
  else
    none

/-- Parsed `XmlName` if cursor points at an element. -/
def name? (c : XmlCursor) : Option XmlName :=
  c.tag?.map XmlName.parse

/-- Local element name (`"tag"`) if cursor points at an element. -/
def localName? (c : XmlCursor) : Option String :=
  c.name?.map (·.localName)

/-- Namespace prefix (`"ns"`) if cursor points at a prefixed element. -/
def prefix? (c : XmlCursor) : Option String :=
  match c.name? with
  | some n => n.prefix?
  | none => none

private def skipAttrsIdxLoop : Nat → XmlTape → Nat → Nat
  | 0, _, pos => pos
  | fuel + 1, t, pos =>
    if pos < t.size then
      if 2 * pos < t.records.size && TapeBits.unpackKindCode (t.records.getD (2 * pos) default) == 4 then
        skipAttrsIdxLoop fuel t (pos + 1)
      else
        pos
    else
      pos

@[inline] private def skipAttrsIdx (t : XmlTape) (pos : Nat) : Nat :=
  skipAttrsIdxLoop (t.size - pos) t pos

private def findAttrLoop : Nat → XmlTape → String → ByteArray → Nat → Option String → Option String
  | 0, _, _, _, _, fallback? => fallback?
  | fuel + 1, t, key, keyBytes, pos, fallback? =>
    let aw0 := (t.records.getD (2 * pos) default)
    let aw1 := (t.records.getD (2 * pos + 1) default)
    let ans := TapeBits.unpackLo32 aw0
    let anl := TapeBits.unpackAux28 aw0
    let vs := TapeBits.unpackLo32 aw1
    let vl := TapeBits.unpackHi32 aw1
    if anl == keyBytes.size && t.source.extract ans (ans + anl) == keyBytes then
      match Parser.unescapeSlice t.source vs (vs + vl) with
      | .ok v => some v
      | .error _ => none
    else
      let fallback' :=
        if fallback?.isNone then
          let parsed := XmlName.parse (utf8ToString (t.source.extract ans (ans + anl)))
          if parsed.localName == key then
            match Parser.unescapeSlice t.source vs (vs + vl) with
            | .ok v => some v
            | .error _ => none
          else none
        else fallback?
      findAttrLoop fuel t key keyBytes (pos + 1) fallback'

/-- Look up and unescape an attribute by `qname` or `localName` without materializing other attributes. -/
def attr? (c : XmlCursor) (key : String) : Option String :=
  let t := c.tape
  if 2 * c.idx + 1 ≥ t.records.size then none
  else
    let w0 := (t.records.getD (2 * c.idx) default)
    let k := TapeBits.unpackKindCode w0
    if k != 1 && k != 3 then none
    else
      let attrEnd := skipAttrsIdx t (c.idx + 1)
      findAttrLoop (attrEnd - (c.idx + 1)) t key key.toUTF8 (c.idx + 1) none

private def collectAttrsLoop : Nat → XmlTape → Nat → Array XmlAttr → Array XmlAttr
  | 0, _, _, out => out
  | fuel + 1, t, pos, out =>
    let aw0 := (t.records.getD (2 * pos) default)
    let aw1 := (t.records.getD (2 * pos + 1) default)
    let ans := TapeBits.unpackLo32 aw0
    let anl := TapeBits.unpackAux28 aw0
    let vs := TapeBits.unpackLo32 aw1
    let vl := TapeBits.unpackHi32 aw1
    let aname := XmlName.parse (utf8ToString (t.source.extract ans (ans + anl)))
    let aval :=
      match Parser.unescapeSlice t.source vs (vs + vl) with
      | .ok v => v
      | .error _ => ""
    collectAttrsLoop fuel t (pos + 1) (out.push { name := aname, value := aval })

/-- Decode all attributes of the element at `c`. -/
def attrs (c : XmlCursor) : Array XmlAttr :=
  let t := c.tape
  if 2 * c.idx + 1 ≥ t.records.size then #[]
  else
    let w0 := (t.records.getD (2 * c.idx) default)
    let k := TapeBits.unpackKindCode w0
    if k != 1 && k != 3 then #[]
    else
      let attrEnd := skipAttrsIdx t (c.idx + 1)
      let cnt := attrEnd - (c.idx + 1)
      collectAttrsLoop cnt t (c.idx + 1) (Array.emptyWithCapacity cnt)

/-- Cursor to the first child node of an `openElem` (`none` for `selfCloseElem` or empty `<a></a>`). -/
def firstChild? (c : XmlCursor) : Option XmlCursor :=
  let t := c.tape
  if 2 * c.idx + 1 ≥ t.records.size then none
  else
    let w0 := (t.records.getD (2 * c.idx) default)
    if TapeBits.unpackKindCode w0 != 1 then none
    else
      let childIdx := skipAttrsIdx t (c.idx + 1)
      if 2 * childIdx < t.records.size && TapeBits.unpackKindCode (t.records.getD (2 * childIdx) default) != 2 then
        some { tape := t, idx := childIdx }
      else
        none

/-- $O(1)$ jump to the next sibling node (skipping the entire subtree of `c` in constant time!). -/
def nextSibling? (c : XmlCursor) : Option XmlCursor :=
  let t := c.tape
  if 2 * c.idx + 1 ≥ t.records.size then none
  else
    let w0 := (t.records.getD (2 * c.idx) default)
    let w1 := (t.records.getD (2 * c.idx + 1) default)
    let k := TapeBits.unpackKindCode w0
    let nextIdx :=
      if k == 1 || k == 3 then TapeBits.unpackHi32 w1
      else c.idx + 1
    if nextIdx < t.size && 2 * nextIdx < t.records.size then
      let nk := TapeBits.unpackKindCode (t.records.getD (2 * nextIdx) default)
      if nk == 2 then none -- hit parent's `closeElem`
      else some { tape := t, idx := nextIdx }
    else
      none

private def collectSiblingsLoop (cur : XmlCursor) (fuel : Nat) (acc : Array XmlCursor) : Array XmlCursor :=
  match fuel with
  | 0 => acc
  | fuel' + 1 =>
    let acc' := acc.push cur
    match cur.nextSibling? with
    | some sib => collectSiblingsLoop sib fuel' acc'
    | none => acc'

/-- All direct child node cursors of `c` (computed via $O(1)$ subtree jumps). -/
def children (c : XmlCursor) : Array XmlCursor :=
  match c.firstChild? with
  | none => #[]
  | some first => collectSiblingsLoop first c.tape.size #[]

/-- All direct child element cursors of `c` (filtering out text/CDATA/comment children). -/
def elements (c : XmlCursor) : Array XmlCursor :=
  Id.run do
    let mut out : Array XmlCursor := #[]
    for ch in c.children do
      match ch.kind? with
      | some .openElem | some .selfCloseElem => out := out.push ch
      | _ => pure ()
    return out

/-- Find the first direct child element cursor matching `tag` (`qname` prioritized over `localName`). -/
def child? (c : XmlCursor) (tag : String) : Option XmlCursor :=
  let elems := c.elements
  Id.run do
    let mut fallback? : Option XmlCursor := none
    for el in elems do
      match el.name? with
      | some n =>
        if n.qname == tag then return some el
        else if fallback?.isNone && n.localName == tag then fallback? := some el
      | none => pure ()
    return fallback?

private def collectTextContentLoop : Nat → XmlTape → Nat → ByteArray → ByteArray
  | 0, _, _, buf => buf
  | fuel + 1, t, pos, buf =>
    let rw0 := (t.records.getD (2 * pos) default)
    let rw1 := (t.records.getD (2 * pos + 1) default)
    let rk := TapeBits.unpackKindCode rw0
    let buf' :=
      if rk == 5 then
        let s := TapeBits.unpackLo32 rw0
        let e := TapeBits.unpackLo32 rw1
        match Parser.unescapeSlice t.source s e with
        | .ok v => Serializer.appendBytes buf v.toUTF8
        | .error _ => buf
      else if rk == 6 then
        let s := TapeBits.unpackLo32 rw0
        let e := TapeBits.unpackLo32 rw1
        Serializer.appendSlice buf t.source s (e - s)
      else
        buf
    collectTextContentLoop fuel t (pos + 1) buf'

/-- Concatenate unescaped text & CDATA descendants of `c` directly from the underlying tape span. -/
def textContent (c : XmlCursor) : String :=
  let t := c.tape
  if 2 * c.idx + 1 ≥ t.records.size then ""
  else
    let w0 := (t.records.getD (2 * c.idx) default)
    let w1 := (t.records.getD (2 * c.idx + 1) default)
    let k := TapeBits.unpackKindCode w0
    if k == 5 then
      let s := TapeBits.unpackLo32 w0
      let e := TapeBits.unpackLo32 w1
      match Parser.unescapeSlice t.source s e with
      | .ok v => v
      | .error _ => ""
    else if k == 6 then
      let s := TapeBits.unpackLo32 w0
      let e := TapeBits.unpackLo32 w1
      utf8ToString (t.source.extract s e)
    else if k == 1 then
      let endIdx := TapeBits.unpackHi32 w1
      let limit := if endIdx ≤ t.size then endIdx else t.size
      let cnt := limit - (c.idx + 1)
      let buf := collectTextContentLoop cnt t (c.idx + 1) (ByteArray.emptyWithCapacity 64)
      utf8ToString buf
    else
      ""

/-- Materialize `XmlNode` for the subtree rooted at cursor `c`. -/
def toNode (c : XmlCursor) : Except XmlError XmlNode := do
  let subTape : XmlTape := { c.tape with rootIdx := c.idx }
  let doc ← subTape.toDocument
  return doc.root

end XmlCursor

end LakeportXml
