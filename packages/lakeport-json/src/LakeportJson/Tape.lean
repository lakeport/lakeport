import LakeportJson.Types
import LakeportJson.Swar
import LakeportJson.Monoid
import LakeportJson.Parser
/-!
# `LakeportJson.Tape` — Two-Stage Parallel SWAR/Monoid Structural Indexer, `JsonTape` & `JsonCursor`

Implements a simdjson-inspired two-stage JSON structural tape over `ByteArray`:
- **Zero-Malloc `Array UInt32` Tape**: Each logical tape node occupies 2 consecutive `UInt32` elements
  (`w0 = (tag4 <<< 28) ||| payload28`, `w1 = offsetOrJump32`), so `lean_box_uint32` (`(v << 1) | 1`)
  performs **zero heap allocations (`malloc`s) per node** on 64-bit platforms while staying 100%
  `wasm32`-clean (`0` literals `≥ 2^31`).
- **Single-thread Fused 1-Pass `USize` SWAR Indexer** (`JsonTape.indexSequential`, auto-selected `< 65536` bytes).
- **Parallel 2-Pass `Task.spawn` Monoid + `USize` SWAR Stage 1** (`JsonTape.indexParallel`, auto-selected `≥ 65536` bytes
  and directly invokable at any chunk size `≥ 1`).
- **Zero-Copy `JsonCursor`**: `O(1)` subtree skipping during `field?` and `at?` navigation, on-demand
  string/number materialization, and fast single-UTF8-pass + `KeyCache` `toJson`.
-/

namespace LakeportJson

/-- Byte-size threshold at or above which `JsonTape.index` auto-dispatches to parallel `Task.spawn`. -/
def parallelThresholdBytes : Nat := 65536

namespace TapeInternal

-- 4-bit node / raw-token tags (all masks built via shifts `< 32`, zero literals `>= 2^31`)
@[inline] def tagNull     : UInt32 := 0
@[inline] def tagFalse    : UInt32 := 1
@[inline] def tagTrue     : UInt32 := 2
@[inline] def tagNum      : UInt32 := 3
@[inline] def tagStrClean : UInt32 := 4
@[inline] def tagStrEsc   : UInt32 := 5
@[inline] def tagArrOpen  : UInt32 := 6
@[inline] def tagArrClose : UInt32 := 7
@[inline] def tagObjOpen  : UInt32 := 8
@[inline] def tagObjClose : UInt32 := 9

-- Stage-1-only raw punctuation tags
@[inline] def rawArrOpen  : UInt32 := 10
@[inline] def rawArrClose : UInt32 := 11
@[inline] def rawObjOpen  : UInt32 := 12
@[inline] def rawObjClose : UInt32 := 13
@[inline] def rawColon    : UInt32 := 14
@[inline] def rawComma    : UInt32 := 15

@[inline] def mask28_32 : UInt32 := ((1 : UInt32) <<< 28) - 1
@[inline] def mask31_32 : UInt32 := ((1 : UInt32) <<< 31) - 1
@[inline] def objFlag32 : UInt32 := (1 : UInt32) <<< 31

@[inline] def packW0 (tag : UInt32) (lo28 : Nat) : UInt32 :=
  (tag <<< 28) ||| (lo28.toUInt32 &&& mask28_32)

@[inline] def packW0U32 (tag : UInt32) (lo28 : UInt32) : UInt32 :=
  (tag <<< 28) ||| (lo28 &&& mask28_32)

@[inline] def wordTag32 (w0 : UInt32) : UInt32 :=
  w0 >>> 28

@[inline] def wordLo28_32 (w0 : UInt32) : Nat :=
  (w0 &&& mask28_32).toNat

@[inline] def pushNode32 (arr : Array UInt32) (w0 w1 : UInt32) : Array UInt32 :=
  (arr.push w0).push w1

/-- True if `b` is whitespace, structural punctuation, or `"` (terminates scalar clusters). -/
@[inline] def isDelimiterOrQuote (b : UInt8) : Bool :=
  Swar.isWsByte b || b == 0x7B || b == 0x7D || b == 0x5B || b == 0x5D ||
  b == 0x3A || b == 0x2C || b == 0x22

@[inline] def isScalarByte (b : UInt8) : Bool :=
  !isDelimiterOrQuote b

/-- Per-chunk Stage 1 scan output (`tokens` stores 2 `UInt32` words `(w0, w1)` per raw token). -/
structure ChunkScanResult where
  tokens   : Array UInt32
  stackSum : StackSummary
  firstErr : Option (Nat × JsonErrorKind)
  deriving Inhabited

/-- Scan a single scalar token starting at `pos` inside an unquoted scalar cluster. -/
@[inline] def scanOneScalar (bs : ByteArray) (pos total : Nat) :
    Except (Nat × JsonErrorKind) (UInt32 × UInt32 × Nat) :=
  let b := (byteAt bs pos)
  if b == 0x6E then
    if pos + 4 ≤ total && (byteAt bs (pos + 1)) == 0x75 &&
        (byteAt bs (pos + 2)) == 0x6C && (byteAt bs (pos + 3)) == 0x6C then
      .ok (packW0 tagNull 4, pos.toUInt32, pos + 4)
    else
      let errOff := if pos + 4 > total then total else pos
      let errKind := if pos + 4 > total && (
          (pos + 1 == total) ||
          (pos + 2 == total && (byteAt bs (pos + 1)) == 0x75) ||
          (pos + 3 == total && (byteAt bs (pos + 1)) == 0x75 && (byteAt bs (pos + 2)) == 0x6C)
        ) then JsonErrorKind.unexpectedEof else .unexpectedToken
      .error (errOff, errKind)
  else if b == 0x74 then
    if pos + 4 ≤ total && (byteAt bs (pos + 1)) == 0x72 &&
        (byteAt bs (pos + 2)) == 0x75 && (byteAt bs (pos + 3)) == 0x65 then
      .ok (packW0 tagTrue 4, pos.toUInt32, pos + 4)
    else
      let errOff := if pos + 4 > total then total else pos
      let errKind := if pos + 4 > total && (
          (pos + 1 == total) ||
          (pos + 2 == total && (byteAt bs (pos + 1)) == 0x72) ||
          (pos + 3 == total && (byteAt bs (pos + 1)) == 0x72 && (byteAt bs (pos + 2)) == 0x75)
        ) then JsonErrorKind.unexpectedEof else .unexpectedToken
      .error (errOff, errKind)
  else if b == 0x66 then
    if pos + 5 ≤ total && (byteAt bs (pos + 1)) == 0x61 &&
        (byteAt bs (pos + 2)) == 0x6C && (byteAt bs (pos + 3)) == 0x73 &&
        (byteAt bs (pos + 4)) == 0x65 then
      .ok (packW0 tagFalse 5, pos.toUInt32, pos + 5)
    else
      let errOff := if pos + 5 > total then total else pos
      let errKind := if pos + 5 > total && (
          (pos + 1 == total) ||
          (pos + 2 == total && (byteAt bs (pos + 1)) == 0x61) ||
          (pos + 3 == total && (byteAt bs (pos + 1)) == 0x61 && (byteAt bs (pos + 2)) == 0x6C) ||
          (pos + 4 == total && (byteAt bs (pos + 1)) == 0x61 && (byteAt bs (pos + 2)) == 0x6C && (byteAt bs (pos + 3)) == 0x73)
        ) then JsonErrorKind.unexpectedEof else .unexpectedToken
      .error (errOff, errKind)
  else if b == 0x2D || isDigitByte b then
    match scanJsonNumberBytes bs pos total with
    | .error e => .error e
    | .ok (_, nextPos) =>
      .ok (packW0 tagNum (nextPos - pos), pos.toUInt32, nextPos)
  else
    .error (pos, .unexpectedToken)

def skipMidStringLoop (bs : ByteArray) (fuel pos stop : Nat) (st : LexState) : Nat × LexState :=
  match fuel with
  | 0 => (pos, st)
  | fuel + 1 =>
    if pos < stop && st != .outStr then
      if st == .inStr then
        let jump := Swar.scanSafeStringRun bs pos stop
        if jump < stop then
          skipMidStringLoop bs fuel (jump + 1) stop (lexStep .inStr ((byteAt bs jump)))
        else
          (jump, .inStr)
      else
        skipMidStringLoop bs fuel (pos + 1) stop (lexStep st ((byteAt bs pos)))
    else
      (pos, st)

def skipMidScalarLoop (bs : ByteArray) (fuel pos stop : Nat) : Nat :=
  match fuel with
  | 0 => pos
  | fuel + 1 =>
    if pos < stop && isScalarByte ((byteAt bs pos)) then
      skipMidScalarLoop bs fuel (pos + 1) stop
    else
      pos

def scanClusterWithToks (bs : ByteArray) (total cfuel cpos : Nat) (ctoks : Array UInt32) :
    (Array UInt32 × Nat × Option (Nat × JsonErrorKind)) :=
  match cfuel with
  | 0 => (ctoks, cpos, none)
  | cfuel + 1 =>
    if cpos < total && isScalarByte ((byteAt bs cpos)) then
      match scanOneScalar bs cpos total with
      | .error err => (ctoks, cpos, some err)
      | .ok (w0, w1, nextPos) =>
        scanClusterWithToks bs total cfuel nextPos (pushNode32 ctoks w0 w1)
    else
      (ctoks, cpos, none)

def scanChunkMainLoop (bs : ByteArray) (fuel pos stop total : Nat)
    (toks : Array UInt32) (sSum : StackSummary) : ChunkScanResult :=
  match fuel with
  | 0 => { tokens := toks, stackSum := sSum, firstErr := none }
  | fuel + 1 =>
    let pos := Swar.skipWhitespace bs pos stop
    if pos ≥ stop then
      { tokens := toks, stackSum := sSum, firstErr := none }
    else
      let b := (byteAt bs pos)
      if b == 0x7B then
        scanChunkMainLoop bs fuel (pos + 1) stop total
          (pushNode32 toks (packW0 rawObjOpen 1) pos.toUInt32)
          (StackSummary.combine sSum { closes := 0, opens := 1 })
      else if b == 0x7D then
        scanChunkMainLoop bs fuel (pos + 1) stop total
          (pushNode32 toks (packW0 rawObjClose 1) pos.toUInt32)
          (StackSummary.combine sSum { closes := 1, opens := 0 })
      else if b == 0x5B then
        scanChunkMainLoop bs fuel (pos + 1) stop total
          (pushNode32 toks (packW0 rawArrOpen 1) pos.toUInt32)
          (StackSummary.combine sSum { closes := 0, opens := 1 })
      else if b == 0x5D then
        scanChunkMainLoop bs fuel (pos + 1) stop total
          (pushNode32 toks (packW0 rawArrClose 1) pos.toUInt32)
          (StackSummary.combine sSum { closes := 1, opens := 0 })
      else if b == 0x3A then
        scanChunkMainLoop bs fuel (pos + 1) stop total
          (pushNode32 toks (packW0 rawColon 1) pos.toUInt32) sSum
      else if b == 0x2C then
        scanChunkMainLoop bs fuel (pos + 1) stop total
          (pushNode32 toks (packW0 rawComma 1) pos.toUInt32) sSum
      else if b == 0x22 then
        match Parser.scanStringToken bs pos with
        | .error err =>
          { tokens := toks, stackSum := sSum, firstErr := some err }
        | .ok (hasEsc, nextPos) =>
          let w0 :=
            if hasEsc then packW0 tagStrEsc (nextPos - pos)
            else packW0 tagStrClean (nextPos - pos - 2)
          let w1 := if hasEsc then pos.toUInt32 else (pos + 1).toUInt32
          scanChunkMainLoop bs fuel nextPos stop total (pushNode32 toks w0 w1) sSum
      else
        let (toks', nextPos, err?) := scanClusterWithToks bs total (total - pos + 1) pos toks
        match err? with
        | some err => { tokens := toks', stackSum := sSum, firstErr := some err }
        | none => scanChunkMainLoop bs fuel nextPos stop total toks' sSum

/-- Pure `Nat` kernel-reducible specification of Stage 1 chunk scanning. -/
def scanChunkSpec (bs : ByteArray) (span : ChunkSpan) : ChunkScanResult :=
  let total := bs.size
  let start := span.start
  let stop := Nat.min span.stop total
  if start ≥ stop then
    { tokens := #[], stackSum := .empty, firstErr := none }
  else
    let capHint := ((stop - start) / 2) + 16
    let toks0 : Array UInt32 := Array.mkEmpty capHint
    let (pos1, st1) :=
      if span.entryState != .outStr then
        skipMidStringLoop bs (stop - start) start stop span.entryState
      else
        (start, .outStr)
    if st1 != .outStr then
      { tokens := toks0, stackSum := .empty, firstErr := none }
    else
      let pos2 :=
        if pos1 == start && start > 0 && pos1 < stop &&
            isScalarByte ((byteAt bs start)) && isScalarByte ((byteAt bs (start - 1))) then
          skipMidScalarLoop bs (stop - pos1) pos1 stop
        else
          pos1
      scanChunkMainLoop bs (stop - start + 2) pos2 stop total toks0 .empty

/-! ### High-Throughput `USize` SWAR Scanners (`0` Heap Allocations Per Token) -/

@[inline] def readHex4BA (bs : @& ByteArray) (lim p0 : USize) (hLim : lim.toNat ≤ bs.size) : UInt32 :=
  if hp0 : p0 < lim then
    let p1 := p0 + 1
    if hp1 : p1 < lim then
      let p2 := p1 + 1
      if hp2 : p2 < lim then
        let p3 := p2 + 1
        if hp3 : p3 < lim then
          let d0 := Parser.FastDom.hexDigitU (Swar.ugetBA bs lim p0 hLim hp0)
          let d1 := Parser.FastDom.hexDigitU (Swar.ugetBA bs lim p1 hLim hp1)
          let d2 := Parser.FastDom.hexDigitU (Swar.ugetBA bs lim p2 hLim hp2)
          let d3 := Parser.FastDom.hexDigitU (Swar.ugetBA bs lim p3 hLim hp3)
          if d0 < 16 && d1 < 16 && d2 < 16 && d3 < 16 then
            (d0 <<< 12) ||| (d1 <<< 8) ||| (d2 <<< 4) ||| d3
          else Parser.FastDom.sentinel32
        else Parser.FastDom.sentinel32
      else Parser.FastDom.sentinel32
    else Parser.FastDom.sentinel32
  else Parser.FastDom.sentinel32

/--
RFC 8259 string end scanner with full `\uXXXX` + UTF-16 surrogate pair validation over `ByteArray`.
Returns `(endAfterCloseQuote, hasEsc)`, or `(0, false)` on any string syntax error.
-/
@[inline] def escBit64 : UInt64 := (1 : UInt64) <<< 63
@[inline] def posMask64 : UInt64 := ((1 : UInt64) <<< 63) - 1

def scanStrEndBA (bs : @& ByteArray) (lim fuel i : USize) (hasEsc : Bool)
    (hLim : lim.toNat ≤ bs.size) : UInt64 :=
  if _hf : fuel == 0 then 0
  else
    let runEnd := Swar.scanSafeRunBA bs lim i hLim
    if hEnd : runEnd < lim then
      let b := Swar.ugetBA bs lim runEnd hLim hEnd
      if b == 0x22 then
        let endU64 := (runEnd + 1).toUInt64
        if hasEsc then escBit64 ||| endU64 else endU64
      else if b < 0x20 then 0
      else
        let p1 := runEnd + 1
        if hp1 : p1 < lim then
          let esc := Swar.ugetBA bs lim p1 hLim hp1
          if esc == 0x22 || esc == 0x5C || esc == 0x2F ||
              esc == 0x62 || esc == 0x66 || esc == 0x6E || esc == 0x72 || esc == 0x74 then
            scanStrEndBA bs lim (fuel - 1) (p1 + 1) true hLim
          else if esc == 0x75 then
            let p2 := p1 + 1
            let u1 := readHex4BA bs lim p2 hLim
            if u1 == Parser.FastDom.sentinel32 then 0
            else if 0xDC00 ≤ u1 && u1 ≤ 0xDFFF then 0
            else if 0xD800 ≤ u1 && u1 ≤ 0xDBFF then
              let p3 := p2 + 4
              if hp3 : p3 < lim then
                let p4 := p3 + 1
                if hp4 : p4 < lim then
                  if Swar.ugetBA bs lim p3 hLim hp3 == 0x5C && Swar.ugetBA bs lim p4 hLim hp4 == 0x75 then
                    let u2 := readHex4BA bs lim (p4 + 1) hLim
                    if 0xDC00 ≤ u2 && u2 ≤ 0xDFFF then
                      scanStrEndBA bs lim (fuel - 1) (p4 + 5) true hLim
                    else 0
                  else 0
                else 0
              else 0
            else
              scanStrEndBA bs lim (fuel - 1) (p2 + 4) true hLim
          else 0
        else 0
    else 0
termination_by fuel.toNat
decreasing_by all_goals exact Swar.usize_pred_lt _hf

/-- Strict RFC 8259 number span scanner over `ByteArray` (`USize` registers, zero allocations). -/
@[inline] def scanNumberEndBA (bs : @& ByteArray) (lim start : USize) (hLim : lim.toNat ≤ bs.size) : USize :=
  if h0 : start < lim then
    let b0 := Swar.ugetBA bs lim start hLim h0
    let p0 := if b0 == 0x2D then start + 1 else start
    if hp0 : p0 < lim then
      let d0 := Swar.ugetBA bs lim p0 hLim hp0
      if d0 - 0x30 ≥ 10 then start
      else
        let p1 :=
          if d0 == 0x30 then
            let n1 := p0 + 1
            if hn1 : n1 < lim then
              if (Swar.ugetBA bs lim n1 hLim hn1) - 0x30 < 10 then start else n1
            else n1
          else
            Swar.skipDigitsBA bs lim (p0 + 1) hLim
        if p1 == start then start
        else
          let p2 :=
            if hp1 : p1 < lim then
              if Swar.ugetBA bs lim p1 hLim hp1 == 0x2E then
                let f0 := p1 + 1
                if hf0 : f0 < lim then
                  if (Swar.ugetBA bs lim f0 hLim hf0) - 0x30 < 10 then
                    Swar.skipDigitsBA bs lim (f0 + 1) hLim
                  else start
                else start
              else p1
            else p1
          if p2 == start then start
          else
            if hp2 : p2 < lim then
              let eCh := Swar.ugetBA bs lim p2 hLim hp2
              if eCh == 0x65 || eCh == 0x45 then
                let e0 := p2 + 1
                let e1 :=
                  if he0 : e0 < lim then
                    let sg := Swar.ugetBA bs lim e0 hLim he0
                    if sg == 0x2B || sg == 0x2D then e0 + 1 else e0
                  else e0
                if he1 : e1 < lim then
                  if (Swar.ugetBA bs lim e1 hLim he1) - 0x30 < 10 then
                    let eEnd := Swar.skipDigitsBA bs lim (e1 + 1) hLim
                    if eEnd - e1 > 4 then start else eEnd
                  else start
                else start
              else p2
            else p2
    else start
  else start

@[inline] def matchTrueBA (bs : @& ByteArray) (lim pos : USize) (hLim : lim.toNat ≤ bs.size) : Bool :=
  let p1 := pos + 1
  if hp1 : p1 < lim then
    let p2 := pos + 2
    if hp2 : p2 < lim then
      let p3 := pos + 3
      if hp3 : p3 < lim then
        Swar.ugetBA bs lim p1 hLim hp1 == 0x72 &&
        Swar.ugetBA bs lim p2 hLim hp2 == 0x75 &&
        Swar.ugetBA bs lim p3 hLim hp3 == 0x65
      else false
    else false
  else false

@[inline] def matchNullBA (bs : @& ByteArray) (lim pos : USize) (hLim : lim.toNat ≤ bs.size) : Bool :=
  let p1 := pos + 1
  if hp1 : p1 < lim then
    let p2 := pos + 2
    if hp2 : p2 < lim then
      let p3 := pos + 3
      if hp3 : p3 < lim then
        Swar.ugetBA bs lim p1 hLim hp1 == 0x75 &&
        Swar.ugetBA bs lim p2 hLim hp2 == 0x6C &&
        Swar.ugetBA bs lim p3 hLim hp3 == 0x6C
      else false
    else false
  else false

@[inline] def matchFalseBA (bs : @& ByteArray) (lim pos : USize) (hLim : lim.toNat ≤ bs.size) : Bool :=
  let p1 := pos + 1
  if hp1 : p1 < lim then
    let p2 := pos + 2
    if hp2 : p2 < lim then
      let p3 := pos + 3
      if hp3 : p3 < lim then
        let p4 := pos + 4
        if hp4 : p4 < lim then
          Swar.ugetBA bs lim p1 hLim hp1 == 0x61 &&
          Swar.ugetBA bs lim p2 hLim hp2 == 0x6C &&
          Swar.ugetBA bs lim p3 hLim hp3 == 0x73 &&
          Swar.ugetBA bs lim p4 hLim hp4 == 0x65
        else false
      else false
    else false
  else false

@[inline] def trailingScalarClusterBA (bs : @& ByteArray) (totU nextPos : USize)
    (hTot : totU.toNat ≤ bs.size) : Bool :=
  if hn : nextPos < totU then
    isScalarByte (Swar.ugetBA bs totU nextPos hTot hn)
  else
    false

def scanChunkFastLoop (bs : @& ByteArray) (stopU totU fuel pos : USize)
    (closes opens : USize) (toks : Array UInt32)
    (hStop : stopU.toNat ≤ bs.size) (hTot : totU.toNat ≤ bs.size) :
    Option (Array UInt32 × StackSummary) :=
  if _hf : fuel == 0 then none
  else
    let pos := Swar.skipWsFastBA bs stopU pos hStop
    if hPosStop : pos < stopU then
      let b := Swar.ugetBA bs stopU pos hStop hPosStop
      if b == 0x7B then
        scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 1) closes (opens + 1)
          (pushNode32 toks (packW0U32 rawObjOpen 1) pos.toUInt32) hStop hTot
      else if b == 0x7D then
        let c1 := if opens > 0 then closes else closes + 1
        let o1 := if opens > 0 then opens - 1 else 0
        scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 1) c1 o1
          (pushNode32 toks (packW0U32 rawObjClose 1) pos.toUInt32) hStop hTot
      else if b == 0x5B then
        scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 1) closes (opens + 1)
          (pushNode32 toks (packW0U32 rawArrOpen 1) pos.toUInt32) hStop hTot
      else if b == 0x5D then
        let c1 := if opens > 0 then closes else closes + 1
        let o1 := if opens > 0 then opens - 1 else 0
        scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 1) c1 o1
          (pushNode32 toks (packW0U32 rawArrClose 1) pos.toUInt32) hStop hTot
      else if b == 0x3A then
        scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 1) closes opens
          (pushNode32 toks (packW0U32 rawColon 1) pos.toUInt32) hStop hTot
      else if b == 0x2C then
        scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 1) closes opens
          (pushNode32 toks (packW0U32 rawComma 1) pos.toUInt32) hStop hTot
      else if b == 0x22 then
        let res64 := scanStrEndBA bs totU (totU - pos + 1) (pos + 1) false hTot
        if res64 == 0 then none
        else
          let nextPos := (res64 &&& posMask64).toUSize
          let hasEsc := (res64 &&& escBit64) != 0
          let lenU := nextPos - pos
          if lenU ≥ ((1 : USize) <<< 28) then none
          else
            let w0 :=
              if hasEsc then packW0U32 tagStrEsc lenU.toUInt32
              else packW0U32 tagStrClean (lenU - 2).toUInt32
            let w1 := if hasEsc then pos.toUInt32 else (pos + 1).toUInt32
            scanChunkFastLoop bs stopU totU (fuel - 1) nextPos closes opens
              (pushNode32 toks w0 w1) hStop hTot
      else if b == 0x74 then
        if matchTrueBA bs totU pos hTot && !trailingScalarClusterBA bs totU (pos + 4) hTot then
          scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 4) closes opens
            (pushNode32 toks (packW0U32 tagTrue 4) pos.toUInt32) hStop hTot
        else none
      else if b == 0x66 then
        if matchFalseBA bs totU pos hTot && !trailingScalarClusterBA bs totU (pos + 5) hTot then
          scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 5) closes opens
            (pushNode32 toks (packW0U32 tagFalse 5) pos.toUInt32) hStop hTot
        else none
      else if b == 0x6E then
        if matchNullBA bs totU pos hTot && !trailingScalarClusterBA bs totU (pos + 4) hTot then
          scanChunkFastLoop bs stopU totU (fuel - 1) (pos + 4) closes opens
            (pushNode32 toks (packW0U32 tagNull 4) pos.toUInt32) hStop hTot
        else none
      else
        let nextPos := scanNumberEndBA bs totU pos hTot
        if nextPos == pos || trailingScalarClusterBA bs totU nextPos hTot then none
        else
          let lenU := nextPos - pos
          if lenU ≥ ((1 : USize) <<< 28) then none
          else
            scanChunkFastLoop bs stopU totU (fuel - 1) nextPos closes opens
              (pushNode32 toks (packW0U32 tagNum lenU.toUInt32) pos.toUInt32) hStop hTot
    else
      some (toks, { closes := closes.toNat, opens := opens.toNat })
termination_by fuel.toNat
decreasing_by all_goals exact Swar.usize_pred_lt _hf

def scanChunkFast (bs : ByteArray) (span : ChunkSpan) : ChunkScanResult :=
  let total := bs.size
  let start := span.start
  let stop := Nat.min span.stop total
  if start ≥ stop then
    { tokens := #[], stackSum := .empty, firstErr := none }
  else if _hFit : total < Parser.FastDom.maxFastInputBytes && total + 4 < USize.size then
    let capHint := ((stop - start) / 2) + 16
    let toks0 : Array UInt32 := Array.mkEmpty capHint
    let (pos1, st1) :=
      if span.entryState != .outStr then
        skipMidStringLoop bs (stop - start) start stop span.entryState
      else
        (start, .outStr)
    if st1 != .outStr then
      { tokens := toks0, stackSum := .empty, firstErr := none }
    else
      let pos2 :=
        if pos1 == start && start > 0 && pos1 < stop &&
            isScalarByte ((byteAt bs start)) && isScalarByte ((byteAt bs (start - 1))) then
          skipMidScalarLoop bs (stop - pos1) pos1 stop
        else
          pos1
      let stopU : USize := USize.ofNat stop
      let totU : USize := USize.ofNat total
      have hStop : stopU.toNat ≤ bs.size :=
        Nat.le_trans USize.toNat_ofNat_le (Nat.min_le_right span.stop total)
      have hTot : totU.toNat ≤ bs.size := USize.toNat_ofNat_le
      match scanChunkFastLoop bs stopU totU (USize.ofNat (stop - start + 2)) (USize.ofNat pos2) 0 0 toks0 hStop hTot with
      | some (toks, sSum) => { tokens := toks, stackSum := sSum, firstErr := none }
      | none => scanChunkSpec bs span
  else
    scanChunkSpec bs span

/--
Stage 1 chunk scanner:
Given `span = { start, stop, entryState }`, extracts all tokens whose opening byte lies in `[start, stop)`.
-/
@[implemented_by scanChunkFast]
def scanChunk (bs : ByteArray) (span : ChunkSpan) : ChunkScanResult :=
  scanChunkSpec bs span

-- Unboxed Stage 2 grammar modes (`UInt8` scalar register, zero heap allocations)
@[inline] def modeExpectValNoClose : UInt8 := 0
@[inline] def modeExpectValClose   : UInt8 := 1
@[inline] def modeExpectKeyNoClose : UInt8 := 2
@[inline] def modeExpectKeyClose   : UInt8 := 3
@[inline] def modeExpectColon      : UInt8 := 4
@[inline] def modeAfterValue       : UInt8 := 5
@[inline] def modeDoneRoot         : UInt8 := 6

/-- Push open container frame `(flag|openNodeIdx, count)` onto `stack : Array UInt32` (2 words per frame). -/
@[inline] def pushOpenFrame32 (stack : Array UInt32) (isObj : Bool) (openNodeIdx : UInt32) : Array UInt32 :=
  let w0 := if isObj then objFlag32 ||| openNodeIdx else openNodeIdx
  (stack.push w0).push 0

@[inline] def bumpTopCount32 (stack : Array UInt32) : Array UInt32 :=
  let cntIdx := stack.size - 1
  stack.setIfInBounds cntIdx ((stack.getD (cntIdx) default) + 1)

def countTotalTokensLoop (chunks : Array ChunkScanResult) (fuel idx acc : Nat) : Nat :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    if idx < chunks.size then
      countTotalTokensLoop chunks fuel (idx + 1) (acc + (chunks.getD (idx) default).tokens.size)
    else
      acc

def assembleChunkToksLoop (bs : ByteArray) (maxDepth : Nat) (toks : Array UInt32)
    (fuel idx : Nat) (nodes : Array UInt32) (stack : Array UInt32) (mode : UInt8) :
    Except JsonError (Array UInt32 × Array UInt32 × UInt8) :=
  match fuel with
  | 0 => .ok (nodes, stack, mode)
  | fuel + 1 =>
    if idx + 1 ≥ toks.size then
      .ok (nodes, stack, mode)
    else
      let w0 := (toks.getD (idx) default)
      let w1 := (toks.getD (idx + 1) default)
      let tag := wordTag32 w0
      let off := w1.toNat
      let nextIdx := idx + 2
      if mode == modeDoneRoot then
        .error (JsonError.atOffset bs off .trailingBytes)
      else if mode == modeExpectValNoClose || mode == modeExpectValClose then
        if tag == rawArrClose then
          if mode == modeExpectValClose && stack.size ≥ 2 && ((stack.getD (stack.size - 2) default) &&& objFlag32) == 0 then
            let openNodeIdx := ((stack.getD (stack.size - 2) default) &&& mask31_32).toNat
            let stack1 := stack.pop.pop
            let closeNodeIdx := (nodes.size >>> 1).toUInt32
            let nodes1 := ((pushNode32 nodes (packW0U32 tagArrClose 0) openNodeIdx.toUInt32).setIfInBounds
              (openNodeIdx * 2) (packW0U32 tagArrOpen 0)).setIfInBounds (openNodeIdx * 2 + 1) closeNodeIdx
            if stack1.size == 0 then
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 stack1 modeDoneRoot
            else
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 (bumpTopCount32 stack1) modeAfterValue
          else
            .error (JsonError.atOffset bs off .unexpectedToken)
        else if tag == rawArrOpen then
          if (stack.size >>> 1) ≥ maxDepth then
            .error (JsonError.atOffset bs off .maxDepthExceeded)
          else
            let openNodeIdx := (nodes.size >>> 1).toUInt32
            assembleChunkToksLoop bs maxDepth toks fuel nextIdx
              (pushNode32 nodes 0 0) (pushOpenFrame32 stack false openNodeIdx) modeExpectValClose
        else if tag == rawObjOpen then
          if (stack.size >>> 1) ≥ maxDepth then
            .error (JsonError.atOffset bs off .maxDepthExceeded)
          else
            let openNodeIdx := (nodes.size >>> 1).toUInt32
            assembleChunkToksLoop bs maxDepth toks fuel nextIdx
              (pushNode32 nodes 0 0) (pushOpenFrame32 stack true openNodeIdx) modeExpectKeyClose
        else if tag == tagNull || tag == tagFalse || tag == tagTrue ||
                tag == tagNum || tag == tagStrClean || tag == tagStrEsc then
          let nodes1 := pushNode32 nodes w0 w1
          if stack.size == 0 then
            assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 stack modeDoneRoot
          else
            assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 (bumpTopCount32 stack) modeAfterValue
        else
          .error (JsonError.atOffset bs off .unexpectedToken)
      else if mode == modeExpectKeyNoClose || mode == modeExpectKeyClose then
        if tag == rawObjClose then
          if mode == modeExpectKeyClose && stack.size ≥ 2 && ((stack.getD (stack.size - 2) default) &&& objFlag32) != 0 then
            let openNodeIdx := ((stack.getD (stack.size - 2) default) &&& mask31_32).toNat
            let stack1 := stack.pop.pop
            let closeNodeIdx := (nodes.size >>> 1).toUInt32
            let nodes1 := ((pushNode32 nodes (packW0U32 tagObjClose 0) openNodeIdx.toUInt32).setIfInBounds
              (openNodeIdx * 2) (packW0U32 tagObjOpen 0)).setIfInBounds (openNodeIdx * 2 + 1) closeNodeIdx
            if stack1.size == 0 then
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 stack1 modeDoneRoot
            else
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 (bumpTopCount32 stack1) modeAfterValue
          else
            .error (JsonError.atOffset bs off .unexpectedToken)
        else if tag == tagStrClean || tag == tagStrEsc then
          assembleChunkToksLoop bs maxDepth toks fuel nextIdx (pushNode32 nodes w0 w1) stack modeExpectColon
        else
          .error (JsonError.atOffset bs off .unexpectedToken)
      else if mode == modeExpectColon then
        if tag == rawColon then
          assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes stack modeExpectValNoClose
        else
          .error (JsonError.atOffset bs off .unexpectedToken)
      else
        -- modeAfterValue
        let topHdr := (stack.getD (stack.size - 2) default)
        let topCnt := (stack.getD (stack.size - 1) default)
        if (topHdr &&& objFlag32) == 0 then
          if tag == rawComma then
            assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes stack modeExpectValNoClose
          else if tag == rawArrClose then
            let openNodeIdx := (topHdr &&& mask31_32).toNat
            let stack1 := stack.pop.pop
            let closeNodeIdx := (nodes.size >>> 1).toUInt32
            let nodes1 := ((pushNode32 nodes (packW0U32 tagArrClose 0) openNodeIdx.toUInt32).setIfInBounds
              (openNodeIdx * 2) (packW0U32 tagArrOpen topCnt)).setIfInBounds (openNodeIdx * 2 + 1) closeNodeIdx
            if stack1.size == 0 then
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 stack1 modeDoneRoot
            else
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 (bumpTopCount32 stack1) modeAfterValue
          else
            .error (JsonError.atOffset bs off .unexpectedToken)
        else
          if tag == rawComma then
            assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes stack modeExpectKeyNoClose
          else if tag == rawObjClose then
            let openNodeIdx := (topHdr &&& mask31_32).toNat
            let stack1 := stack.pop.pop
            let closeNodeIdx := (nodes.size >>> 1).toUInt32
            let nodes1 := ((pushNode32 nodes (packW0U32 tagObjClose 0) openNodeIdx.toUInt32).setIfInBounds
              (openNodeIdx * 2) (packW0U32 tagObjOpen topCnt)).setIfInBounds (openNodeIdx * 2 + 1) closeNodeIdx
            if stack1.size == 0 then
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 stack1 modeDoneRoot
            else
              assembleChunkToksLoop bs maxDepth toks fuel nextIdx nodes1 (bumpTopCount32 stack1) modeAfterValue
          else
            .error (JsonError.atOffset bs off .unexpectedToken)

def assembleChunksLoop (bs : ByteArray) (maxDepth : Nat) (chunks : Array ChunkScanResult)
    (fuel cIdx : Nat) (nodes : Array UInt32) (stack : Array UInt32) (mode : UInt8) :
    Except JsonError (Array UInt32 × UInt8) :=
  match fuel with
  | 0 => .ok (nodes, mode)
  | fuel + 1 =>
    if cIdx < chunks.size then
      let chunk := (chunks.getD (cIdx) default)
      match assembleChunkToksLoop bs maxDepth chunk.tokens (chunk.tokens.size >>> 1) 0 nodes stack mode with
      | .error e => .error e
      | .ok (nodes', stack', mode') =>
        match chunk.firstErr with
        | some (errOff, errKind) =>
          if mode' == modeDoneRoot then
            .error (JsonError.atOffset bs errOff .trailingBytes)
          else
            .error (JsonError.atOffset bs errOff errKind)
        | none =>
          assembleChunksLoop bs maxDepth chunks fuel (cIdx + 1) nodes' stack' mode'
    else
      .ok (nodes, mode)

/-- Pure `Nat` kernel-reducible specification of Stage 2 tape assembly. -/
def assembleTapeSpec (bs : ByteArray) (chunks : Array ChunkScanResult) (maxDepth : Nat := Parser.defaultMaxDepth) :
    Except JsonError (Array UInt32) :=
  let estWords := countTotalTokensLoop chunks chunks.size 0 32
  match assembleChunksLoop bs maxDepth chunks chunks.size 0 (Array.mkEmpty estWords) (Array.mkEmpty 64) modeExpectValNoClose with
  | .error e => .error e
  | .ok (nodes, mode) =>
    if mode == modeDoneRoot then .ok nodes
    else .error (JsonError.atOffset bs bs.size .unexpectedEof)

@[inline] def pushOpenFrameReg (stack : Array UInt32) (isObj : Bool) (openNodeIdx parentCnt : UInt32) : Array UInt32 :=
  let w0 := if isObj then objFlag32 ||| openNodeIdx else openNodeIdx
  (stack.push w0).push parentCnt

@[inline] def patchClose32 (nodes : Array UInt32) (openIdxU : USize) (openTag closeTag cnt : UInt32) : Array UInt32 :=
  let closeNodeIdx := (nodes.usize >>> 1).toUInt32
  let n1 := pushNode32 nodes (packW0U32 closeTag 0) openIdxU.toUInt32
  let i0 := openIdxU <<< 1
  let i1 := i0 + 1
  if hi0 : i0 < n1.usize then
    if hi1 : i1 < n1.usize then
      have hSz : n1.usize.toNat ≤ n1.size := USize.toNat_ofNat_le
      let n2 := n1.uset i0 (packW0U32 openTag cnt) (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp hi0) hSz)
      n2.uset i1 closeNodeIdx (by simp [n2]; exact Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp hi1) hSz)
    else n1
  else n1

structure AsmState (σ : Type) where
  rNodes : ST.Ref σ (Array UInt32)
  rStack : ST.Ref σ (Array UInt32)
  rCnt   : ST.Ref σ UInt32
  rMode  : ST.Ref σ UInt8

def assembleFastToksLoop {σ : Type} (toks : @& Array UInt32) (tLen fuel idx maxDepth2 : USize)
    (mode : UInt8) (curCnt : UInt32) (nodes stack : Array UInt32)
    (st : @& AsmState σ) (hLen : tLen.toNat ≤ toks.size) : ST σ Bool := do
  if _hf : fuel == 0 then
    return false
  else
    let idx1 := idx + 1
    if h1 : idx1 < tLen then
      if h0 : idx < tLen then
        let w0 := toks.uget idx (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp h0) hLen)
        let w1 := toks.uget idx1 (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp h1) hLen)
        let tag := wordTag32 w0
        let nextIdx := idx + 2
        if mode == modeDoneRoot then
          return false
        else if mode == modeExpectValNoClose || mode == modeExpectValClose then
          if tag == rawArrClose then
            if mode == modeExpectValClose && stack.usize ≥ 2 then
              let topHdr := (stack.getD (stack.size - 2) default)
              let parentCnt := (stack.getD (stack.size - 1) default)
              if (topHdr &&& objFlag32) == 0 then
                let openIdxU := (topHdr &&& mask31_32).toUSize
                let stack1 := stack.pop.pop
                let nodes1 := patchClose32 nodes openIdxU tagArrOpen tagArrClose 0
                if stack1.usize == 0 then
                  assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeDoneRoot 0 nodes1 stack1 st hLen
                else
                  assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeAfterValue (parentCnt + 1) nodes1 stack1 st hLen
              else return false
            else return false
          else if tag == rawArrOpen then
            if stack.usize ≥ maxDepth2 then return false
            else
              let openNodeIdx := (nodes.usize >>> 1).toUInt32
              assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeExpectValClose 0
                (pushNode32 nodes 0 0) (pushOpenFrameReg stack false openNodeIdx curCnt) st hLen
          else if tag == rawObjOpen then
            if stack.usize ≥ maxDepth2 then return false
            else
              let openNodeIdx := (nodes.usize >>> 1).toUInt32
              assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeExpectKeyClose 0
                (pushNode32 nodes 0 0) (pushOpenFrameReg stack true openNodeIdx curCnt) st hLen
          else if tag ≤ tagStrEsc then
            let nodes1 := pushNode32 nodes w0 w1
            if stack.usize == 0 then
              assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeDoneRoot 0 nodes1 stack st hLen
            else
              assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeAfterValue (curCnt + 1) nodes1 stack st hLen
          else return false
        else if mode == modeExpectKeyNoClose || mode == modeExpectKeyClose then
          if tag == rawObjClose then
            if mode == modeExpectKeyClose && stack.usize ≥ 2 then
              let topHdr := (stack.getD (stack.size - 2) default)
              let parentCnt := (stack.getD (stack.size - 1) default)
              if (topHdr &&& objFlag32) != 0 then
                let openIdxU := (topHdr &&& mask31_32).toUSize
                let stack1 := stack.pop.pop
                let nodes1 := patchClose32 nodes openIdxU tagObjOpen tagObjClose 0
                if stack1.usize == 0 then
                  assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeDoneRoot 0 nodes1 stack1 st hLen
                else
                  assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeAfterValue (parentCnt + 1) nodes1 stack1 st hLen
              else return false
            else return false
          else if tag == tagStrClean || tag == tagStrEsc then
            assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeExpectColon curCnt
              (pushNode32 nodes w0 w1) stack st hLen
          else return false
        else if mode == modeExpectColon then
          if tag == rawColon then
            assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeExpectValNoClose curCnt nodes stack st hLen
          else return false
        else
          let topHdr := (stack.getD (stack.size - 2) default)
          let parentCnt := (stack.getD (stack.size - 1) default)
          if (topHdr &&& objFlag32) == 0 then
            if tag == rawComma then
              assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeExpectValNoClose curCnt nodes stack st hLen
            else if tag == rawArrClose then
              let openIdxU := (topHdr &&& mask31_32).toUSize
              let stack1 := stack.pop.pop
              let nodes1 := patchClose32 nodes openIdxU tagArrOpen tagArrClose curCnt
              if stack1.usize == 0 then
                assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeDoneRoot 0 nodes1 stack1 st hLen
              else
                assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeAfterValue (parentCnt + 1) nodes1 stack1 st hLen
            else return false
          else
            if tag == rawComma then
              assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeExpectKeyNoClose curCnt nodes stack st hLen
            else if tag == rawObjClose then
              let openIdxU := (topHdr &&& mask31_32).toUSize
              let stack1 := stack.pop.pop
              let nodes1 := patchClose32 nodes openIdxU tagObjOpen tagObjClose curCnt
              if stack1.usize == 0 then
                assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeDoneRoot 0 nodes1 stack1 st hLen
              else
                assembleFastToksLoop toks tLen (fuel - 1) nextIdx maxDepth2 modeAfterValue (parentCnt + 1) nodes1 stack1 st hLen
            else return false
      else return false
    else
      st.rNodes.set nodes
      st.rStack.set stack
      st.rCnt.set curCnt
      st.rMode.set mode
      return true
termination_by fuel.toNat
decreasing_by all_goals exact Swar.usize_pred_lt _hf

def assembleTapeFast (bs : ByteArray) (chunks : Array ChunkScanResult) (maxDepth : Nat := Parser.defaultMaxDepth) :
    Except JsonError (Array UInt32) :=
  let estWords := countTotalTokensLoop chunks chunks.size 0 32
  if estWords + 16 < USize.size && maxDepth * 2 < USize.size then
    let maxDepth2 : USize := USize.ofNat (maxDepth * 2)
    let optNodes : Option (Array UInt32) := runST fun σ => do
      let rNodes ← ST.mkRef (σ := σ) (Array.mkEmpty estWords)
      let rStack ← ST.mkRef (σ := σ) (Array.mkEmpty 64)
      let rCnt   ← ST.mkRef (σ := σ) (0 : UInt32)
      let rMode  ← ST.mkRef (σ := σ) modeExpectValNoClose
      let st : AsmState σ := { rNodes, rStack, rCnt, rMode }
      let mut ok := true
      for i in [0:chunks.size] do
        if ok then
          let chunk := (chunks.getD (i) default)
          if chunk.firstErr.isSome then
            ok := false
          else
            let toks := chunk.tokens
            let tLen : USize := USize.ofNat toks.size
            have hLen : tLen.toNat ≤ toks.size := USize.toNat_ofNat_le
            let nodes ← rNodes.get
            rNodes.set #[]
            let stack ← rStack.get
            rStack.set #[]
            let curCnt ← rCnt.get
            let mode ← rMode.get
            ok ← assembleFastToksLoop toks tLen ((tLen >>> 1) + 2) 0 maxDepth2 mode curCnt nodes stack st hLen
      if !ok then
        return none
      let finalMode ← rMode.get
      if finalMode == modeDoneRoot then
        let finalNodes ← rNodes.get
        return some finalNodes
      else
        return none
    match optNodes with
    | some nodes => .ok nodes
    | none => assembleTapeSpec bs chunks maxDepth
  else
    assembleTapeSpec bs chunks maxDepth

/--
Stage 2 tape assembler: validates RFC 8259 structural grammar across `chunks` left-to-right
and emits the flat `Array UInt32` tape (`2` unboxed `UInt32` words per node).
-/
@[implemented_by assembleTapeFast]
def assembleTape (bs : ByteArray) (chunks : Array ChunkScanResult) (maxDepth : Nat := Parser.defaultMaxDepth) :
    Except JsonError (Array UInt32) :=
  assembleTapeSpec bs chunks maxDepth

/-! ### Fused Single-Pass 1-Core `USize` `tape32Loop` (`170+ MB/s` Sequential Indexer) -/

def tape32Loop (bs : @& ByteArray) (lim fuel pos maxDepth2 : USize) (mode : UInt8) (curCnt : UInt32)
    (nodes stack : Array UInt32) (hLim : lim.toNat ≤ bs.size) : Option (Array UInt32) :=
  if _hf : fuel == 0 then none
  else
    let pos := Swar.skipWsFastBA bs lim pos hLim
    if hPos : pos < lim then
      let b := Swar.ugetBA bs lim pos hLim hPos
      if mode == 0 || mode == 1 then
        if b == 0x22 then
          let res64 := scanStrEndBA bs lim (lim - pos + 1) (pos + 1) false hLim
          if res64 == 0 then none
          else
            let nextPos := (res64 &&& posMask64).toUSize
            let hasEsc := (res64 &&& escBit64) != 0
            let lenU := nextPos - pos
            if lenU ≥ ((1 : USize) <<< 28) then none
            else
              let w0 :=
                if hasEsc then packW0U32 tagStrEsc lenU.toUInt32
                else packW0U32 tagStrClean (lenU - 2).toUInt32
              let w1 := if hasEsc then pos.toUInt32 else (pos + 1).toUInt32
              let nodes1 := pushNode32 nodes w0 w1
              if stack.usize == 0 then
                if Swar.skipWsFastBA bs lim nextPos hLim == lim then some nodes1 else none
              else
                tape32Loop bs lim (fuel - 1) nextPos maxDepth2 5 (curCnt + 1) nodes1 stack hLim
        else if b == 0x7B then
          if stack.usize ≥ maxDepth2 then none
          else
            let openNodeIdx := (nodes.usize >>> 1).toUInt32
            tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 3 0
              (pushNode32 nodes 0 0) (pushOpenFrameReg stack true openNodeIdx curCnt) hLim
        else if b == 0x5B then
          if stack.usize ≥ maxDepth2 then none
          else
            let openNodeIdx := (nodes.usize >>> 1).toUInt32
            tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 1 0
              (pushNode32 nodes 0 0) (pushOpenFrameReg stack false openNodeIdx curCnt) hLim
        else if b == 0x5D && mode == 1 && stack.usize ≥ 2 then
          let topHdr := (stack.getD (stack.size - 2) default)
          let parentCnt := (stack.getD (stack.size - 1) default)
          if (topHdr &&& objFlag32) == 0 then
            let openIdxU := (topHdr &&& mask31_32).toUSize
            let stack1 := stack.pop.pop
            let nodes1 := patchClose32 nodes openIdxU tagArrOpen tagArrClose 0
            if stack1.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 1) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 5 (parentCnt + 1) nodes1 stack1 hLim
          else none
        else if b == 0x74 then
          if matchTrueBA bs lim pos hLim then
            let nodes1 := pushNode32 nodes (packW0U32 tagTrue 4) pos.toUInt32
            if stack.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 4) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 4) maxDepth2 5 (curCnt + 1) nodes1 stack hLim
          else none
        else if b == 0x66 then
          if matchFalseBA bs lim pos hLim then
            let nodes1 := pushNode32 nodes (packW0U32 tagFalse 5) pos.toUInt32
            if stack.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 5) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 5) maxDepth2 5 (curCnt + 1) nodes1 stack hLim
          else none
        else if b == 0x6E then
          if matchNullBA bs lim pos hLim then
            let nodes1 := pushNode32 nodes (packW0U32 tagNull 4) pos.toUInt32
            if stack.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 4) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 4) maxDepth2 5 (curCnt + 1) nodes1 stack hLim
          else none
        else
          let nextPos := scanNumberEndBA bs lim pos hLim
          if nextPos == pos then none
          else
            let lenU := nextPos - pos
            if lenU ≥ ((1 : USize) <<< 28) then none
            else
              let nodes1 := pushNode32 nodes (packW0U32 tagNum lenU.toUInt32) pos.toUInt32
              if stack.usize == 0 then
                if Swar.skipWsFastBA bs lim nextPos hLim == lim then some nodes1 else none
              else
                tape32Loop bs lim (fuel - 1) nextPos maxDepth2 5 (curCnt + 1) nodes1 stack hLim
      else if mode == 2 || mode == 3 then
        if b == 0x22 then
          let res64 := scanStrEndBA bs lim (lim - pos + 1) (pos + 1) false hLim
          if res64 == 0 then none
          else
            let afterKey := (res64 &&& posMask64).toUSize
            let hasEsc := (res64 &&& escBit64) != 0
            let lenU := afterKey - pos
            if lenU ≥ ((1 : USize) <<< 28) then none
            else
              let colonPos := Swar.skipWsFastBA bs lim afterKey hLim
              if hc : colonPos < lim then
                if Swar.ugetBA bs lim colonPos hLim hc == 0x3A then
                  let w0 :=
                    if hasEsc then packW0U32 tagStrEsc lenU.toUInt32
                    else packW0U32 tagStrClean (lenU - 2).toUInt32
                  let w1 := if hasEsc then pos.toUInt32 else (pos + 1).toUInt32
                  tape32Loop bs lim (fuel - 1) (colonPos + 1) maxDepth2 0 curCnt (pushNode32 nodes w0 w1) stack hLim
                else none
              else none
        else if b == 0x7D && mode == 3 && stack.usize ≥ 2 then
          let topHdr := (stack.getD (stack.size - 2) default)
          let parentCnt := (stack.getD (stack.size - 1) default)
          if (topHdr &&& objFlag32) != 0 then
            let openIdxU := (topHdr &&& mask31_32).toUSize
            let stack1 := stack.pop.pop
            let nodes1 := patchClose32 nodes openIdxU tagObjOpen tagObjClose 0
            if stack1.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 1) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 5 (parentCnt + 1) nodes1 stack1 hLim
          else none
        else none
      else
        let topHdr := (stack.getD (stack.size - 2) default)
        let parentCnt := (stack.getD (stack.size - 1) default)
        if (topHdr &&& objFlag32) == 0 then
          if b == 0x2C then
            tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 0 curCnt nodes stack hLim
          else if b == 0x5D then
            let openIdxU := (topHdr &&& mask31_32).toUSize
            let stack1 := stack.pop.pop
            let nodes1 := patchClose32 nodes openIdxU tagArrOpen tagArrClose curCnt
            if stack1.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 1) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 5 (parentCnt + 1) nodes1 stack1 hLim
          else none
        else
          if b == 0x2C then
            tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 2 curCnt nodes stack hLim
          else if b == 0x7D then
            let openIdxU := (topHdr &&& mask31_32).toUSize
            let stack1 := stack.pop.pop
            let nodes1 := patchClose32 nodes openIdxU tagObjOpen tagObjClose curCnt
            if stack1.usize == 0 then
              if Swar.skipWsFastBA bs lim (pos + 1) hLim == lim then some nodes1 else none
            else
              tape32Loop bs lim (fuel - 1) (pos + 1) maxDepth2 5 (parentCnt + 1) nodes1 stack1 hLim
          else none
    else none
termination_by fuel.toNat
decreasing_by all_goals exact Swar.usize_pred_lt _hf

/-- Decode a string node (`tagStrClean` or `tagStrEsc`) from `source`. -/
@[inline] def decodeTapeString (source : ByteArray) (w0 w1 : UInt32) : Option String :=
  let tag := wordTag32 w0
  let off := w1.toNat
  let len := wordLo28_32 w0
  if tag == tagStrClean then
    String.fromUTF8? (source.extract off (off + len))
  else if tag == tagStrEsc then
    match Parser.parseStringAt source off with
    | .ok (s, _) => some s
    | .error _ => none
  else
    none

def byteSliceEqLoop (source : ByteArray) (off : Nat) (target : ByteArray) (fuel i len : Nat) : Bool :=
  match fuel with
  | 0 => true
  | fuel + 1 =>
    if i < len then
      if (byteAt source (off + i)) == (byteAt target i) then
        byteSliceEqLoop source off target fuel (i + 1) len
      else
        false
    else
      true

/-- Zero-allocation byte-equality check for matching an object key node against `target : ByteArray`. -/
@[inline] def tapeKeyMatches (source : ByteArray) (w0 w1 : UInt32) (targetStr : String) (targetBytes : ByteArray) : Bool :=
  let tag := wordTag32 w0
  if tag == tagStrClean then
    let off := w1.toNat
    let len := wordLo28_32 w0
    if len != targetBytes.size then false
    else byteSliceEqLoop source off targetBytes len 0 len
  else if tag == tagStrEsc then
    match Parser.parseStringAt source w1.toNat with
    | .ok (s, _) => s == targetStr
    | .error _ => false
  else
    false

def spawnScanTasksLoop (b : ByteArray) (spans : Array ChunkSpan) (fuel idx : Nat)
    (acc : Array (Task ChunkScanResult)) : Array (Task ChunkScanResult) :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    if idx < spans.size then
      let span := (spans.getD (idx) default)
      let t := Task.spawn fun _ => scanChunk b span
      spawnScanTasksLoop b spans fuel (idx + 1) (acc.push t)
    else
      acc

def collectScanResultsLoop (tasks : Array (Task ChunkScanResult)) (fuel idx : Nat)
    (acc : Array ChunkScanResult) : Array ChunkScanResult :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    if h : idx < tasks.size then
      collectScanResultsLoop tasks fuel (idx + 1) (acc.push tasks[idx].get)
    else
      acc

end TapeInternal

/-! ## Public `JsonTape` & Zero-Copy `JsonCursor` API -/

/--
Flat `Array UInt32` structural index over an immutable UTF-8 `ByteArray` (`2` unboxed `UInt32` words per node).
Container headers store jump indices so `JsonCursor` skips arbitrarily large subtrees in `O(1)`.
-/
structure JsonTape where
  source : ByteArray
  nodes  : Array UInt32
  deriving Inhabited

instance : Repr JsonTape where
  reprPrec t _ := s!"<JsonTape bytes={t.source.size} nodes={t.nodes.size >>> 1}>"

/-- Lightweight `(JsonTape, logicalNodeIndex)` cursor for zero-copy traversal. -/
structure JsonCursor where
  tape : JsonTape
  idx  : Nat
  deriving Inhabited

instance : Repr JsonCursor where
  reprPrec c _ := s!"<JsonCursor idx={c.idx} nodes={c.tape.nodes.size >>> 1}>"

namespace JsonTape

open TapeInternal

/--
Index `b` using the 2-pass parallel `Task.spawn` monoid + SWAR scanner with explicit `chunkSize`.
Works identically for any `chunkSize ≥ 1` (even 17-byte chunks slicing mid-escape or mid-surrogate!).
-/
def indexParallel (chunkSize : Nat) (b : ByteArray) (maxDepth : Nat := Parser.defaultMaxDepth) :
    Except JsonError JsonTape :=
  match Swar.validateUtf8 b with
  | some badOff => .error (JsonError.atOffset b badOff .invalidUtf8)
  | none =>
    if b.size == 0 then
      .error (JsonError.atOffset b 0 .unexpectedEof)
    else
      let (spans, _finalLexState) := resolveChunksParallel b (if chunkSize == 0 then 1 else chunkSize)
      let scanTasks := spawnScanTasksLoop b spans spans.size 0 (Array.mkEmpty spans.size)
      let results := collectScanResultsLoop scanTasks scanTasks.size 0 (Array.mkEmpty scanTasks.size)
      match assembleTape b results maxDepth with
      | .error e => .error e
      | .ok nodes => .ok { source := b, nodes }

/-- Pure `Nat` kernel-reducible specification of single-thread structural indexing. -/
def indexSequentialSpec (b : ByteArray) (maxDepth : Nat := Parser.defaultMaxDepth) (skipUtf8 : Bool := false) :
    Except JsonError JsonTape :=
  let utf8Err := if skipUtf8 then none else Swar.validateUtf8 b
  match utf8Err with
  | some badOff => .error (JsonError.atOffset b badOff .invalidUtf8)
  | none =>
    if b.size == 0 then
      .error (JsonError.atOffset b 0 .unexpectedEof)
    else
      let span : ChunkSpan := { start := 0, stop := b.size, entryState := .outStr }
      let res := scanChunk b span
      match assembleTape b #[res] maxDepth with
      | .error e => .error e
      | .ok nodes => .ok { source := b, nodes }

def indexSequentialFast (b : ByteArray) (maxDepth : Nat := Parser.defaultMaxDepth) (skipUtf8 : Bool := false) :
    Except JsonError JsonTape :=
  let validUtf8 := skipUtf8 || b.IsValidUTF8
  if !validUtf8 then
    indexSequentialSpec b maxDepth false
  else if _hFit : b.size > 0 && b.size < Parser.FastDom.maxFastInputBytes && b.size + 4 < USize.size then
    let lim : USize := USize.ofNat b.size
    have hLim : lim.toNat ≤ b.size := USize.toNat_ofNat_le
    let nodes0 : Array UInt32 := Array.mkEmpty (b.size / 3 + 32)
    let stack0 : Array UInt32 := Array.mkEmpty 64
    match tape32Loop b lim (lim + 2) 0 (USize.ofNat (maxDepth * 2)) 0 0 nodes0 stack0 hLim with
    | some nodes => .ok { source := b, nodes }
    | none => indexSequentialSpec b maxDepth true
  else
    indexSequentialSpec b maxDepth true

/-- Single-thread fused 1-pass `USize` SWAR structural indexer (`0` heap allocations per node). -/
@[implemented_by indexSequentialFast]
def indexSequential (b : ByteArray) (maxDepth : Nat := Parser.defaultMaxDepth) (skipUtf8 : Bool := false) :
    Except JsonError JsonTape :=
  indexSequentialSpec b maxDepth skipUtf8

/--
Build a zero-copy `JsonTape` over `b`, automatically using single-thread SWAR for `< 65536` bytes
and parallel 2-pass `Task.spawn` monoid indexing for `≥ 65536` bytes.
-/
def index (b : ByteArray) : Except JsonError JsonTape :=
  if b.size < parallelThresholdBytes then
    indexSequential b
  else
    let targetChunk := Nat.max parallelThresholdBytes ((b.size + 11) / 12)
    indexParallel targetChunk b

/-- Build a `JsonTape` from a `String` (`O(1)` UTF-8 projection). -/
@[inline] def indexString (s : String) : Except JsonError JsonTape :=
  let b := s.toUTF8
  if b.size < parallelThresholdBytes then
    indexSequential b Parser.defaultMaxDepth true
  else
    let targetChunk := Nat.max parallelThresholdBytes ((b.size + 11) / 12)
    indexParallel targetChunk b

/-- Obtain a `JsonCursor` positioned at the root value of `t`. -/
@[inline] def root (t : JsonTape) : JsonCursor :=
  { tape := t, idx := 0 }

end JsonTape

namespace JsonCursor

open TapeInternal

/-- Number of logical nodes stored in `nodes : Array UInt32`. -/
@[inline] def nodeCount (nodes : Array UInt32) : Nat :=
  nodes.size >>> 1

/-- Advance past the value at logical index `pos` in `O(1)` time by jumping via container `closeIdx` headers. -/
@[inline] def nextValueIdx (nodes : Array UInt32) (pos : Nat) : Nat :=
  let w0 := (nodes.getD (pos * 2) default)
  let tag := wordTag32 w0
  if tag == tagArrOpen || tag == tagObjOpen then
    (nodes.getD (pos * 2 + 1) default).toNat + 1
  else
    pos + 1

/-- True if the cursor points at JSON `null`. -/
@[inline] def isNull (c : JsonCursor) : Bool :=
  if c.idx * 2 + 1 < c.tape.nodes.size then
    wordTag32 (c.tape.nodes.getD (c.idx * 2) default) == tagNull
  else
    false

/-- Extract `Bool` if the cursor points at `true` or `false`. -/
@[inline] def asBool? (c : JsonCursor) : Option Bool :=
  if c.idx * 2 + 1 < c.tape.nodes.size then
    let tag := wordTag32 (c.tape.nodes.getD (c.idx * 2) default)
    if tag == tagTrue then some true
    else if tag == tagFalse then some false
    else none
  else
    none

/-- Materialize `String` on demand if the cursor points at a JSON string. -/
def asString? (c : JsonCursor) : Option String :=
  if c.idx * 2 + 1 < c.tape.nodes.size then
    decodeTapeString c.tape.source (c.tape.nodes.getD (c.idx * 2) default) (c.tape.nodes.getD (c.idx * 2 + 1) default)
  else
    none

/-- Materialize `JsonNumber` on demand if the cursor points at a JSON number. -/
def asNum? (c : JsonCursor) : Option JsonNumber :=
  if c.idx * 2 + 1 < c.tape.nodes.size then
    let w0 := (c.tape.nodes.getD (c.idx * 2) default)
    let w1 := (c.tape.nodes.getD (c.idx * 2 + 1) default)
    if wordTag32 w0 == tagNum then
      let off := w1.toNat
      let len := wordLo28_32 w0
      match scanJsonNumberBytes c.tape.source off (off + len) with
      | .ok (n, _) => some n
      | .error _ => none
    else
      none
  else
    none

/-- Materialize `Int` on demand if the cursor points at an integral JSON number. -/
@[inline] def asInt? (c : JsonCursor) : Option Int :=
  match c.asNum? with
  | some n => n.toInt?
  | none => none

/-- Materialize `Nat` on demand if the cursor points at a non-negative integral JSON number. -/
@[inline] def asNat? (c : JsonCursor) : Option Nat :=
  match c.asNum? with
  | some n => n.toNat?
  | none => none

def findFieldLoop (t : JsonTape) (k : String) (kBytes : ByteArray) (fuel cur : Nat) : Option JsonCursor :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    let nodes := t.nodes
    if (cur + 1) * 2 + 1 ≥ nodes.size then
      none
    else
      let kw0 := (nodes.getD (cur * 2) default)
      let kw1 := (nodes.getD (cur * 2 + 1) default)
      let valIdx := cur + 1
      if tapeKeyMatches t.source kw0 kw1 k kBytes then
        some { tape := t, idx := valIdx }
      else
        findFieldLoop t k kBytes fuel (nextValueIdx nodes valIdx)

/--
Navigate to field `k` of a JSON object in zero-copy fashion, skipping non-matching nested
objects/arrays in `O(1)` per field via tape jump indices.
-/
def field? (c : JsonCursor) (k : String) : Option JsonCursor :=
  let nodes := c.tape.nodes
  if c.idx * 2 + 1 ≥ nodes.size then
    none
  else
    let hdr0 := (nodes.getD (c.idx * 2) default)
    if wordTag32 hdr0 != tagObjOpen then
      none
    else
      let fieldCount := wordLo28_32 hdr0
      findFieldLoop c.tape k k.toUTF8 fieldCount (c.idx + 1)

def hopArrayLoop (nodes : Array UInt32) (fuel cur : Nat) : Option Nat :=
  match fuel with
  | 0 => some cur
  | fuel + 1 =>
    if cur * 2 + 1 ≥ nodes.size then none
    else hopArrayLoop nodes fuel (nextValueIdx nodes cur)

/--
Navigate to element `i` of a JSON array in zero-copy fashion, checking bounds in `O(1)`
and hopping over preceding nested elements in `O(1)` per sibling.
-/
def at? (c : JsonCursor) (i : Nat) : Option JsonCursor :=
  let nodes := c.tape.nodes
  if c.idx * 2 + 1 ≥ nodes.size then
    none
  else
    let hdr0 := (nodes.getD (c.idx * 2) default)
    if wordTag32 hdr0 != tagArrOpen then
      none
    else
      let elemCount := wordLo28_32 hdr0
      if i ≥ elemCount then
        none
      else
        match hopArrayLoop nodes i (c.idx + 1) with
        | some targetIdx => some { tape := c.tape, idx := targetIdx }
        | none => none

inductive MatFrame where
  | arr (elems : Array Json)
  | obj (fields : Array (String × Json)) (pendingKey : Option String)
  deriving Inhabited

@[inline] def decodeScalarNode (source : ByteArray) (w0 w1 : UInt32) : Json :=
  let tag := wordTag32 w0
  if tag == tagNull then .null
  else if tag == tagFalse then .bool false
  else if tag == tagTrue then .bool true
  else if tag == tagNum then
    let off := w1.toNat
    let len := wordLo28_32 w0
    match scanJsonNumberBytes source off (off + len) with
    | .ok (n, _) => .num n
    | .error _ => .num JsonNumber.zero
  else
    .str ((decodeTapeString source w0 w1).getD "")

@[inline] def pushToMatStack (stack : Array MatFrame) (val : Json) : Array MatFrame :=
  let top := (stack.getD (stack.size - 1) default)
  let stack0 := stack.pop
  match top with
  | .arr elems => stack0.push (.arr (elems.push val))
  | .obj fields (some k) => stack0.push (.obj (fields.push (k, val)) none)
  | .obj fields none => stack0.push (.obj fields none)

def toJsonLoop (source : ByteArray) (nodes : Array UInt32) (fuel pos endIdx : Nat)
    (stack : Array MatFrame) : Json :=
  match fuel with
  | 0 => .null
  | fuel + 1 =>
    if pos > endIdx then
      .null
    else
      let w0 := (nodes.getD (pos * 2) default)
      let w1 := (nodes.getD (pos * 2 + 1) default)
      let tag := wordTag32 w0
      let expectingKey :=
        if stack.size > 0 then
          match (stack.getD (stack.size - 1) default) with
          | .obj _ none => tag != tagObjClose
          | _ => false
        else
          false
      if expectingKey then
        let top := (stack.getD (stack.size - 1) default)
        let stack0 := stack.pop
        match top with
        | .obj fields none =>
          let k := (decodeTapeString source w0 w1).getD ""
          toJsonLoop source nodes fuel (pos + 1) endIdx (stack0.push (.obj fields (some k)))
        | other =>
          toJsonLoop source nodes fuel (pos + 1) endIdx (stack0.push other)
      else if tag == tagArrOpen then
        toJsonLoop source nodes fuel (pos + 1) endIdx
          (stack.push (.arr (Array.mkEmpty (wordLo28_32 w0))))
      else if tag == tagObjOpen then
        toJsonLoop source nodes fuel (pos + 1) endIdx
          (stack.push (.obj (Array.mkEmpty (wordLo28_32 w0)) none))
      else if tag == tagArrClose then
        if stack.size > 0 then
          let top := (stack.getD (stack.size - 1) default)
          let stack1 := stack.pop
          match top with
          | .arr elems =>
            let completed := Json.arr elems
            if stack1.size == 0 then completed
            else toJsonLoop source nodes fuel (pos + 1) endIdx (pushToMatStack stack1 completed)
          | _ => .null
        else .null
      else if tag == tagObjClose then
        if stack.size > 0 then
          let top := (stack.getD (stack.size - 1) default)
          let stack1 := stack.pop
          match top with
          | .obj fields _ =>
            let completed := Json.obj fields
            if stack1.size == 0 then completed
            else toJsonLoop source nodes fuel (pos + 1) endIdx (pushToMatStack stack1 completed)
          | _ => .null
        else .null
      else
        let val := decodeScalarNode source w0 w1
        if stack.size == 0 then val
        else toJsonLoop source nodes fuel (pos + 1) endIdx (pushToMatStack stack val)

/-- Pure `Nat` kernel-reducible specification of `JsonCursor.toJson`. -/
def toJsonSpec (c : JsonCursor) : Json :=
  let nodes := c.tape.nodes
  let source := c.tape.source
  let nNodes := nodes.size >>> 1
  if c.idx ≥ nNodes then
    .null
  else
    let rw0 := (nodes.getD (c.idx * 2) default)
    let rw1 := (nodes.getD (c.idx * 2 + 1) default)
    let rootTag := wordTag32 rw0
    if rootTag != tagArrOpen && rootTag != tagObjOpen then
      decodeScalarNode source rw0 rw1
    else
      let endIdx := Nat.min rw1.toNat (nNodes - 1)
      toJsonLoop source nodes (endIdx - c.idx + 2) c.idx endIdx #[]

/-! ### Fast Single-UTF8-Pass + `KeyCache` Tape Materializer (`toJsonFast`) -/

@[inline] def decodeTapeCleanStrFast (s : @& String) (lim : USize)
    (hLim : lim.toNat ≤ s.utf8ByteSize) (off len : UInt32) : String :=
  let bOff := off.toUSize
  let eOff := (off + len).toUSize
  if he : eOff < lim then
    Parser.FastDom.fastExtractClean s lim bOff eOff hLim he
  else
    String.Internal.extract s ⟨off.toNat⟩ ⟨(off + len).toNat⟩

structure TapeMatCtx (σ : Type) where
  rIdx   : ST.Ref σ UInt32
  kcMeta : ST.Ref σ (Array UInt32)
  kcStrs : ST.Ref σ (Array String)

@[inline] def decodeTapeKeyST {σ : Type} (s : @& String) (lim : USize)
    (hLim : lim.toNat ≤ s.utf8ByteSize) (source : @& ByteArray) (w0 w1 : UInt32)
    (ctx : @& TapeMatCtx σ) : ST σ String := do
  let tag := wordTag32 w0
  let len32 := w0 &&& mask28_32
  if tag == tagStrClean && len32 > 0 && len32 ≤ 32 then
    let bOff := w1.toUSize
    let eOff := (w1 + len32).toUSize
    if he : eOff < lim then
      if hbLt : bOff < eOff then
        have hb : bOff < lim := by
          have := USize.lt_iff_toNat_lt.mp hbLt
          have := USize.lt_iff_toNat_lt.mp he
          exact USize.lt_iff_toNat_lt.mpr (by omega)
        let b0 := (Swar.ugetS s lim bOff hLim hb).toUSize
        let bLast := (Swar.ugetS s lim (eOff - 1) hLim (by
          have := USize.lt_iff_toNat_lt.mp hbLt
          have := USize.lt_iff_toNat_lt.mp he
          have _hSz := USize.size_eq
          have h1Sz : 1 < USize.size := by omega
          have h1 : (1 : USize).toNat = 1 := USize.toNat_ofNat_of_lt h1Sz
          rw [USize.lt_iff_toNat_lt, USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [h1]; omega)), h1]
          omega)).toUSize
        let slotU := (len32.toUSize * 31 + b0 * 131 + bLast * 17) &&& 63
        let mIdxU := slotU <<< 1
        let metaArr ← ctx.kcMeta.get
        if hm1 : mIdxU + 1 < metaArr.usize then
          let cOff := (metaArr.getD (mIdxU.toNat) default)
          let cLen := (metaArr.getD ((mIdxU + 1).toNat) default)
          if cLen == len32 && Parser.FastDom.eqBytesStr s lim cOff.toUSize bOff len32.toUSize hLim then
            let strs ← ctx.kcStrs.get
            return (strs.getD (slotU.toNat) default)
          else
            let kStr := Parser.FastDom.fastExtractClean s lim bOff eOff hLim he
            ctx.kcMeta.modify fun m => (m.setIfInBounds mIdxU.toNat w1).setIfInBounds (mIdxU + 1).toNat len32
            ctx.kcStrs.modify fun a => a.setIfInBounds slotU.toNat kStr
            return kStr
        else
          return Parser.FastDom.fastExtractClean s lim bOff eOff hLim he
      else
        return decodeTapeCleanStrFast s lim hLim w1 len32
    else
      return decodeTapeCleanStrFast s lim hLim w1 len32
  else if tag == tagStrClean then
    return decodeTapeCleanStrFast s lim hLim w1 len32
  else
    return (decodeTapeString source w0 w1).getD ""

@[inline] def decodeScalarNodeFast (s : @& String) (lim : USize) (hLim : lim.toNat ≤ s.utf8ByteSize)
    (source : @& ByteArray) (w0 w1 : UInt32) : Json :=
  let tag := wordTag32 w0
  if tag == tagNull then Parser.FastDom.jNull
  else if tag == tagFalse then Parser.FastDom.jFalse
  else if tag == tagTrue then Parser.FastDom.jTrue
  else if tag == tagStrClean then
    .str (decodeTapeCleanStrFast s lim hLim w1 (w0 &&& mask28_32))
  else if tag == tagNum then
    let len32 := w0 &&& mask28_32
    let p0 := w1.toUSize
    let pEnd := (w1 + len32).toUSize
    if len32 ≤ 18 then
      if hpEnd : pEnd ≤ lim then
        if hp0 : p0 < lim then
          let b0 := Swar.ugetS s lim p0 hLim hp0
          let neg := b0 == 0x2D
          let dStart := if neg then p0 + 1 else p0
          let pAfterInt := Swar.skipDigitsStr s pEnd dStart (Nat.le_trans (USize.le_iff_toNat_le.mp hpEnd) hLim)
          if pAfterInt == pEnd then
            let acc := Swar.accumDigitsU64Str s pEnd dStart 0 (Nat.le_trans (USize.le_iff_toNat_le.mp hpEnd) hLim)
            Parser.FastDom.mkFastIntJson neg acc
          else
            decodeScalarNode source w0 w1
        else
          decodeScalarNode source w0 w1
      else
        decodeScalarNode source w0 w1
    else
      decodeScalarNode source w0 w1
  else
    decodeScalarNode source w0 w1

mutual
def toJsonValST {σ : Type} (s : @& String) (lim : USize) (hLim : lim.toNat ≤ s.utf8ByteSize)
    (source : @& ByteArray) (nodes : @& Array UInt32) (nLen : USize) (hNodes : nLen.toNat ≤ nodes.size)
    (depth : Nat) (ctx : @& TapeMatCtx σ) : ST σ Json := do
  match depth with
  | 0 =>
    ctx.rIdx.set Parser.FastDom.sentinel32
    return Parser.FastDom.jNull
  | depth + 1 =>
    let pos32 ← ctx.rIdx.get
    if pos32 == Parser.FastDom.sentinel32 then
      return Parser.FastDom.jNull
    let i0 := pos32.toUSize <<< 1
    let i1 := i0 + 1
    if h1 : i1 < nLen then
      if h0 : i0 < nLen then
        let w0 := nodes.uget i0 (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp h0) hNodes)
        let w1 := nodes.uget i1 (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp h1) hNodes)
        let tag := wordTag32 w0
        if tag == tagArrOpen then
          let cnt := w0 &&& mask28_32
          if cnt == 0 then
            ctx.rIdx.set (w1 + 1)
            return Parser.FastDom.jEmptyArr
          else
            ctx.rIdx.set (pos32 + 1)
            let elems ← toJsonArrST s lim hLim source nodes nLen hNodes depth cnt.toUSize (Array.mkEmpty cnt.toNat) ctx
            let endCheck ← ctx.rIdx.get
            if endCheck != Parser.FastDom.sentinel32 then
              ctx.rIdx.set (w1 + 1)
            return Json.arr elems
        else if tag == tagObjOpen then
          let cnt := w0 &&& mask28_32
          if cnt == 0 then
            ctx.rIdx.set (w1 + 1)
            return Parser.FastDom.jEmptyObj
          else
            ctx.rIdx.set (pos32 + 1)
            let fields ← toJsonObjST s lim hLim source nodes nLen hNodes depth cnt.toUSize (Array.mkEmpty cnt.toNat) ctx
            let endCheck ← ctx.rIdx.get
            if endCheck != Parser.FastDom.sentinel32 then
              ctx.rIdx.set (w1 + 1)
            return Json.obj fields
        else
          ctx.rIdx.set (pos32 + 1)
          return decodeScalarNodeFast s lim hLim source w0 w1
      else
        ctx.rIdx.set Parser.FastDom.sentinel32
        return Parser.FastDom.jNull
    else
      ctx.rIdx.set Parser.FastDom.sentinel32
      return Parser.FastDom.jNull
termination_by (depth, 0)
decreasing_by all_goals simp_wf; exact Prod.Lex.left _ _ (Nat.lt_succ_self _)

def toJsonArrST {σ : Type} (s : @& String) (lim : USize) (hLim : lim.toNat ≤ s.utf8ByteSize)
    (source : @& ByteArray) (nodes : @& Array UInt32) (nLen : USize) (hNodes : nLen.toNat ≤ nodes.size)
    (depth : Nat) (rem : USize) (acc : Array Json) (ctx : @& TapeMatCtx σ) : ST σ (Array Json) := do
  if _hr : rem == 0 then
    return acc
  else
    let v ← toJsonValST s lim hLim source nodes nLen hNodes depth ctx
    let cur ← ctx.rIdx.get
    if cur == Parser.FastDom.sentinel32 then
      return #[]
    toJsonArrST s lim hLim source nodes nLen hNodes depth (rem - 1) (acc.push v) ctx
termination_by (depth, rem.toNat + 1)
decreasing_by
  · simp_wf; exact Prod.Lex.right _ (Nat.zero_lt_succ _)
  · simp_wf; exact Prod.Lex.right _ (Nat.add_lt_add_right (Swar.usize_pred_lt _hr) 1)

def toJsonObjST {σ : Type} (s : @& String) (lim : USize) (hLim : lim.toNat ≤ s.utf8ByteSize)
    (source : @& ByteArray) (nodes : @& Array UInt32) (nLen : USize) (hNodes : nLen.toNat ≤ nodes.size)
    (depth : Nat) (rem : USize) (acc : Array (String × Json)) (ctx : @& TapeMatCtx σ) :
    ST σ (Array (String × Json)) := do
  if _hr : rem == 0 then
    return acc
  else
    let kIdx ← ctx.rIdx.get
    if kIdx == Parser.FastDom.sentinel32 then
      return #[]
    let ki0 := kIdx.toUSize <<< 1
    let ki1 := ki0 + 1
    if hk1 : ki1 < nLen then
      if hk0 : ki0 < nLen then
        let kw0 := nodes.uget ki0 (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp hk0) hNodes)
        let kw1 := nodes.uget ki1 (Nat.lt_of_lt_of_le (USize.lt_iff_toNat_lt.mp hk1) hNodes)
        ctx.rIdx.set (kIdx + 1)
        let kStr ← decodeTapeKeyST s lim hLim source kw0 kw1 ctx
        let val ← toJsonValST s lim hLim source nodes nLen hNodes depth ctx
        let cur ← ctx.rIdx.get
        if cur == Parser.FastDom.sentinel32 then
          return #[]
        toJsonObjST s lim hLim source nodes nLen hNodes depth (rem - 1) (acc.push (kStr, val)) ctx
      else
        ctx.rIdx.set Parser.FastDom.sentinel32
        return #[]
    else
      ctx.rIdx.set Parser.FastDom.sentinel32
      return #[]
termination_by (depth, rem.toNat + 1)
decreasing_by
  · simp_wf; exact Prod.Lex.right _ (Nat.zero_lt_succ _)
  · simp_wf; exact Prod.Lex.right _ (Nat.add_lt_add_right (Swar.usize_pred_lt _hr) 1)
end

def toJsonFast (c : JsonCursor) : Json :=
  let nodes := c.tape.nodes
  let source := c.tape.source
  let nNodes := nodes.size >>> 1
  if c.idx ≥ nNodes then
    .null
  else if hValid : source.IsValidUTF8 then
    let s := String.fromUTF8 source hValid
    if _hFit : s.utf8ByteSize < USize.size && nodes.size < Parser.FastDom.maxFastInputBytes && nodes.size < USize.size then
      let lim : USize := USize.ofNat s.utf8ByteSize
      have hLim : lim.toNat ≤ s.utf8ByteSize := USize.toNat_ofNat_le
      let nLen : USize := USize.ofNat nodes.size
      have hNodes : nLen.toNat ≤ nodes.size := USize.toNat_ofNat_le
      let optRes : Option Json := runST fun σ => do
        let rIdx ← ST.mkRef (σ := σ) c.idx.toUInt32
        let kcMeta ← ST.mkRef (σ := σ) Parser.FastDom.initKcMeta
        let kcStrs ← ST.mkRef (σ := σ) Parser.FastDom.initKcStrs
        let j ← toJsonValST s lim hLim source nodes nLen hNodes 65 ⟨rIdx, kcMeta, kcStrs⟩
        let endIdx ← rIdx.get
        if endIdx == Parser.FastDom.sentinel32 then
          return none
        else
          return some j
      match optRes with
      | some j => j
      | none => toJsonSpec c
    else
      toJsonSpec c
  else
    toJsonSpec c

/--
Materialize the `Json` AST subtree rooted at `c` using an explicit heap stack (`O(1)` C stack),
exact pre-sized `Array.mkEmpty` allocations from tape container counts, `KeyCache`, and single-UTF8-pass `fastExtractClean`.
-/
@[implemented_by toJsonFast]
def toJson (c : JsonCursor) : Json :=
  toJsonSpec c

end JsonCursor

namespace Json

/--
Parse `b` into `Json` using the 2-pass parallel `Task.spawn` monoid + SWAR tape indexer
with configurable `chunkSize` (defaults to `65536` bytes; supports arbitrary sizes down to `1` byte).
-/
def parseParallel (chunkSize : Nat := parallelThresholdBytes) (b : ByteArray) : Except JsonError Json := do
  let tape ← JsonTape.indexParallel chunkSize b
  return tape.root.toJson

/--
Auto-dispatching `ByteArray` DOM parser: uses single-pass SWAR + `KeyCache` `Json.parseBytes`
for full `Json` AST materialization (use `JsonTape.index` for parallel zero-copy `JsonCursor` indexing).
-/
@[inline] def parseAuto (b : ByteArray) : Except JsonError Json :=
  Json.parseBytes b

end Json

end LakeportJson
