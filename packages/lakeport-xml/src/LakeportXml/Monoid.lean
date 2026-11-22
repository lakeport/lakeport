import LakeportXml.Swar
/-!
# `LakeportXml.Monoid` — XML Lexical Transition Monoid, Bicyclic Tag-Stack Monoid & Parallel Reducer

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).

1. **`XmlLexState` & `XmlLexTrans`**: 22-state deterministic XML 1.0 lexical transducer covering
   content, tags, double/single-quoted attributes (`>` inside quotes safe!), processing instructions
   `<?...?>`, comments `<!--...-->`, `<![CDATA[...]]>`, and `<!...>` declarations.
   Its state-to-state transition table `XmlLexTrans` forms a strict finite transformation monoid
   enabling associative parallel prefix scans via `Task.spawn`.
2. **`TagStackSummary`**: Bicyclic monoid `(closes, opens)` summarizing unmatched closing and opening
   element tags across arbitrary parallel document slices.
-/
namespace LakeportXml

/-- Finite 22-state XML 1.0 lexical automaton state. -/
inductive XmlLexState where
  | content
  | ltSeen
  | ltBang
  | pi
  | inTag
  | attrDQ
  | attrSQ
  | piQ
  | ltBangDash
  | comment
  | commentDash1
  | commentDash2
  | cdata1
  | cdata2
  | cdata3
  | cdata4
  | cdata5
  | cdata6
  | cdata
  | cdataBracket1
  | cdataBracket2
  | decl
  deriving Repr, DecidableEq, BEq, Inhabited

namespace XmlLexState

@[inline] def toIdx : XmlLexState → Nat
  | .content => 0
  | .ltSeen => 1
  | .ltBang => 2
  | .pi => 3
  | .inTag => 4
  | .attrDQ => 5
  | .attrSQ => 6
  | .piQ => 7
  | .ltBangDash => 8
  | .comment => 9
  | .commentDash1 => 10
  | .commentDash2 => 11
  | .cdata1 => 12
  | .cdata2 => 13
  | .cdata3 => 14
  | .cdata4 => 15
  | .cdata5 => 16
  | .cdata6 => 17
  | .cdata => 18
  | .cdataBracket1 => 19
  | .cdataBracket2 => 20
  | .decl => 21

end XmlLexState

/-- Single-byte deterministic XML lexical state transition. -/
@[inline] def xmlLexStep (s : XmlLexState) (b : UInt8) : XmlLexState :=
  match s with
  | .content =>
    if b == 0x3C then .ltSeen else .content
  | .ltSeen =>
    if b == 0x21 then .ltBang
    else if b == 0x3F then .pi
    else if b == 0x3E then .content
    else if b == 0x22 then .attrDQ
    else if b == 0x27 then .attrSQ
    else .inTag
  | .ltBang =>
    if b == 0x2D then .ltBangDash
    else if b == 0x5B then .cdata1
    else if b == 0x3E then .content
    else .decl
  | .pi =>
    if b == 0x3F then .piQ else .pi
  | .piQ =>
    if b == 0x3E then .content
    else if b == 0x3F then .piQ
    else .pi
  | .inTag =>
    if b == 0x22 then .attrDQ
    else if b == 0x27 then .attrSQ
    else if b == 0x3E then .content
    else .inTag
  | .attrDQ =>
    if b == 0x22 then .inTag else .attrDQ
  | .attrSQ =>
    if b == 0x27 then .inTag else .attrSQ
  | .ltBangDash =>
    if b == 0x2D then .comment
    else if b == 0x3E then .content
    else .decl
  | .comment =>
    if b == 0x2D then .commentDash1 else .comment
  | .commentDash1 =>
    if b == 0x2D then .commentDash2 else .comment
  | .commentDash2 =>
    if b == 0x3E then .content
    else if b == 0x2D then .commentDash2
    else .comment
  | .cdata1 =>
    if b == 0x43 then .cdata2 else if b == 0x3E then .content else .decl -- 'C'
  | .cdata2 =>
    if b == 0x44 then .cdata3 else if b == 0x3E then .content else .decl -- 'D'
  | .cdata3 =>
    if b == 0x41 then .cdata4 else if b == 0x3E then .content else .decl -- 'A'
  | .cdata4 =>
    if b == 0x54 then .cdata5 else if b == 0x3E then .content else .decl -- 'T'
  | .cdata5 =>
    if b == 0x41 then .cdata6 else if b == 0x3E then .content else .decl -- 'A'
  | .cdata6 =>
    if b == 0x5B then .cdata else if b == 0x3E then .content else .decl  -- '['
  | .cdata =>
    if b == 0x5D then .cdataBracket1 else .cdata
  | .cdataBracket1 =>
    if b == 0x5D then .cdataBracket2 else .cdata
  | .cdataBracket2 =>
    if b == 0x3E then .content
    else if b == 0x5D then .cdataBracket2
    else .cdata
  | .decl =>
    if b == 0x3E then .content else .decl

/--
Endomorphism table `XmlLexState → XmlLexState` over all 22 XML lexical states.
Forms a strict associative monoid under diagram-order composition `comp`.
-/
structure XmlLexTrans where
  sContent       : XmlLexState
  sLtSeen        : XmlLexState
  sLtBang        : XmlLexState
  sPi            : XmlLexState
  sInTag         : XmlLexState
  sAttrDQ        : XmlLexState
  sAttrSQ        : XmlLexState
  sPiQ           : XmlLexState
  sLtBangDash    : XmlLexState
  sComment       : XmlLexState
  sCommentDash1  : XmlLexState
  sCommentDash2  : XmlLexState
  sCdata1        : XmlLexState
  sCdata2        : XmlLexState
  sCdata3        : XmlLexState
  sCdata4        : XmlLexState
  sCdata5        : XmlLexState
  sCdata6        : XmlLexState
  sCdata         : XmlLexState
  sCdataBracket1 : XmlLexState
  sCdataBracket2 : XmlLexState
  sDecl          : XmlLexState
  deriving Repr, DecidableEq, BEq, Inhabited

namespace XmlLexTrans

/-- Evaluate transition summary `t` on starting state `s`. -/
@[inline] def eval (t : XmlLexTrans) (s : XmlLexState) : XmlLexState :=
  match s with
  | .content       => t.sContent
  | .ltSeen        => t.sLtSeen
  | .ltBang        => t.sLtBang
  | .pi            => t.sPi
  | .inTag         => t.sInTag
  | .attrDQ        => t.sAttrDQ
  | .attrSQ        => t.sAttrSQ
  | .piQ           => t.sPiQ
  | .ltBangDash    => t.sLtBangDash
  | .comment       => t.sComment
  | .commentDash1  => t.sCommentDash1
  | .commentDash2  => t.sCommentDash2
  | .cdata1        => t.sCdata1
  | .cdata2        => t.sCdata2
  | .cdata3        => t.sCdata3
  | .cdata4        => t.sCdata4
  | .cdata5        => t.sCdata5
  | .cdata6        => t.sCdata6
  | .cdata         => t.sCdata
  | .cdataBracket1 => t.sCdataBracket1
  | .cdataBracket2 => t.sCdataBracket2
  | .decl          => t.sDecl

/-- Tabulate any state map `f : XmlLexState → XmlLexState` into `XmlLexTrans`. -/
@[inline] def ofFn (f : XmlLexState → XmlLexState) : XmlLexTrans :=
  { sContent       := f .content
    sLtSeen        := f .ltSeen
    sLtBang        := f .ltBang
    sPi            := f .pi
    sInTag         := f .inTag
    sAttrDQ        := f .attrDQ
    sAttrSQ        := f .attrSQ
    sPiQ           := f .piQ
    sLtBangDash    := f .ltBangDash
    sComment       := f .comment
    sCommentDash1  := f .commentDash1
    sCommentDash2  := f .commentDash2
    sCdata1        := f .cdata1
    sCdata2        := f .cdata2
    sCdata3        := f .cdata3
    sCdata4        := f .cdata4
    sCdata5        := f .cdata5
    sCdata6        := f .cdata6
    sCdata         := f .cdata
    sCdataBracket1 := f .cdataBracket1
    sCdataBracket2 := f .cdataBracket2
    sDecl          := f .decl }

/-- Identity transition (`id.eval s = s`). -/
def id : XmlLexTrans := ofFn (fun s => s)

/-- Diagram-order composition: apply `a` first, then `b` (`(comp a b).eval s = b.eval (a.eval s)`). -/
@[inline] def comp (a b : XmlLexTrans) : XmlLexTrans :=
  ofFn (fun s => b.eval (a.eval s))

/-- Single-byte generator in `XmlLexTrans`. -/
@[inline] def ofByte (b : UInt8) : XmlLexTrans :=
  ofFn (fun s => xmlLexStep s b)

end XmlLexTrans

/-- Pure specification fold of `XmlLexTrans` over a byte list. -/
def xmlLexSummarizeList : List UInt8 → XmlLexTrans
  | [] => XmlLexTrans.id
  | b :: bs => XmlLexTrans.comp (XmlLexTrans.ofByte b) (xmlLexSummarizeList bs)

/-- Pure specification fold of `XmlLexTrans` across partitioned byte chunks. -/
def xmlLexSummarizeChunks : List (List UInt8) → XmlLexTrans
  | [] => XmlLexTrans.id
  | c :: cs => XmlLexTrans.comp (xmlLexSummarizeList c) (xmlLexSummarizeChunks cs)

/-! ## SWAR-Accelerated Exact Chunk Transition Scanner -/

private def runLexFastLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → Nat → XmlLexState → XmlLexState
  | 0, _, _, _, _, s => s
  | fuel + 1, b, limit, hlim, pos, s =>
    if h : pos < limit then
      match s with
      | .content =>
        let hit := Swar.scanByteSwar b pos limit 0x3C
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.ltSeen else xmlLexStep .content (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .content
      | .attrDQ =>
        let hit := Swar.scanByteSwar b pos limit 0x22
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.inTag else xmlLexStep .attrDQ (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .attrDQ
      | .attrSQ =>
        let hit := Swar.scanByteSwar b pos limit 0x27
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.inTag else xmlLexStep .attrSQ (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .attrSQ
      | .pi =>
        let hit := Swar.scanByteSwar b pos limit 0x3F
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.piQ else xmlLexStep .pi (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .pi
      | .comment =>
        let hit := Swar.scanByteSwar b pos limit 0x2D
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.commentDash1 else xmlLexStep .comment (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .comment
      | .cdata =>
        let hit := Swar.scanByteSwar b pos limit 0x5D
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.cdataBracket1 else xmlLexStep .cdata (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .cdata
      | .decl =>
        let hit := Swar.scanByteSwar b pos limit 0x3E
        if hit < limit then
          let next := if hit ≥ pos then hit + 1 else pos + 1
          let st := if hit ≥ pos then XmlLexState.content else xmlLexStep .decl (b[pos]'(Nat.lt_of_lt_of_le h hlim))
          runLexFastLoop fuel b limit hlim next st
        else
          .decl
      | _ =>
        runLexFastLoop fuel b limit hlim (pos + 1) (xmlLexStep s (b[pos]'(Nat.lt_of_lt_of_le h hlim)))
    else
      s

/-- Run the exact XML lexical DFA across `b[start..stop]` from starting state `s0` using SWAR skips. -/
def xmlLexRunRange (b : ByteArray) (start stop : Nat) (s0 : XmlLexState) : XmlLexState :=
  let limit := if stop ≤ b.size then stop else b.size
  if hlim : limit ≤ b.size then
    if start ≥ limit then s0
    else runLexFastLoop (limit - start) b limit hlim start s0
  else
    s0

private def stepByteRange : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → Nat → XmlLexTrans → XmlLexTrans
  | 0, _, _, _, _, t => t
  | fuel + 1, b, limit, hlim, pos, t =>
    if h : pos < limit then
      stepByteRange fuel b limit hlim (pos + 1)
        (t.comp (XmlLexTrans.ofByte (b[pos]'(Nat.lt_of_lt_of_le h hlim))))
    else
      t

private def allStates : Array XmlLexState :=
  #[ .content, .ltSeen, .ltBang, .pi, .inTag, .attrDQ, .attrSQ, .piQ,
     .ltBangDash, .comment, .commentDash1, .commentDash2,
     .cdata1, .cdata2, .cdata3, .cdata4, .cdata5, .cdata6,
     .cdata, .cdataBracket1, .cdataBracket2, .decl ]

/--
Compute the exact `XmlLexTrans` summary for `b[start..stop]`.
First steps a 128-byte prefix so transient/tag/quote states coalesce, then evaluates the remaining
suffix via SWAR with a 22-slot state memo table so coalesced states are scanned only once.
-/
def xmlLexSummarizeBytes (b : ByteArray) (start stop : Nat) : XmlLexTrans :=
  let limit := if stop ≤ b.size then stop else b.size
  if hlim : limit ≤ b.size then
    if _hge : start ≥ limit then
      XmlLexTrans.id
    else if _h128 : limit - start ≤ 128 then
      stepByteRange (limit - start) b limit hlim start XmlLexTrans.id
    else
      let mid := start + 128
      let prefixTrans := stepByteRange 128 b mid (by omega) start XmlLexTrans.id
      let remFuel := limit - mid
      Id.run do
        let mut memo : Array (Option XmlLexState) := Array.replicate 22 none
        let mut out : Array XmlLexState := Array.emptyWithCapacity 22
        for s in allStates do
          let q := prefixTrans.eval s
          let qi := q.toIdx
          match memo.getD qi none with
          | some cached =>
            out := out.push cached
          | none =>
            let ans := runLexFastLoop remFuel b limit hlim mid q
            memo := memo.setIfInBounds qi (some ans)
            out := out.push ans
        return {
          sContent       := out.getD 0 .content
          sLtSeen        := out.getD 1 .ltSeen
          sLtBang        := out.getD 2 .ltBang
          sPi            := out.getD 3 .pi
          sInTag         := out.getD 4 .inTag
          sAttrDQ        := out.getD 5 .attrDQ
          sAttrSQ        := out.getD 6 .attrSQ
          sPiQ           := out.getD 7 .piQ
          sLtBangDash    := out.getD 8 .ltBangDash
          sComment       := out.getD 9 .comment
          sCommentDash1  := out.getD 10 .commentDash1
          sCommentDash2  := out.getD 11 .commentDash2
          sCdata1        := out.getD 12 .cdata1
          sCdata2        := out.getD 13 .cdata2
          sCdata3        := out.getD 14 .cdata3
          sCdata4        := out.getD 15 .cdata4
          sCdata5        := out.getD 16 .cdata5
          sCdata6        := out.getD 17 .cdata6
          sCdata         := out.getD 18 .cdata
          sCdataBracket1 := out.getD 19 .cdataBracket1
          sCdataBracket2 := out.getD 20 .cdataBracket2
          sDecl          := out.getD 21 .decl
        }
  else
    XmlLexTrans.id

/-- Per-chunk Pass-1 lexical boundary metadata produced by parallel `Task.spawn` scan. -/
structure ChunkLexBoundary where
  startOffset : Nat
  endOffset : Nat
  entryState : XmlLexState
  /-- State immediately BEFORE `startOffset - 1` (used to detect whether `startOffset - 1` closed markup). -/
  prevPenultState : XmlLexState
  /-- First invalid UTF-8 lead offset starting strictly inside this chunk (if any). -/
  utf8Err? : Option Nat
  deriving Repr, DecidableEq, BEq, Inhabited

private def expectedTailConts (b : ByteArray) (start : Nat) : Nat :=
  if start == 0 || start > b.size then 0
  else
    let b1 := (byteAt b (start - 1))
    if 0xC2 ≤ b1 && b1 ≤ 0xDF then 1
    else if 0xE0 ≤ b1 && b1 ≤ 0xEF then 2
    else if 0xF0 ≤ b1 && b1 ≤ 0xF4 then 3
    else if (b1 &&& 0xC0) == 0x80 && start ≥ 2 then
      let b2 := (byteAt b (start - 2))
      if 0xE0 ≤ b2 && b2 ≤ 0xEF then 1
      else if 0xF0 ≤ b2 && b2 ≤ 0xF4 then 2
      else if (b2 &&& 0xC0) == 0x80 && start ≥ 3 then
        let b3 := (byteAt b (start - 3))
        if 0xF0 ≤ b3 && b3 ≤ 0xF4 then 1 else 0
      else 0
    else 0

private def validateChunkUtf8 (b : ByteArray) (start stop : Nat) : Option Nat :=
  let limit := if stop ≤ b.size then stop else b.size
  if start ≥ limit then none
  else if start == 0 && b.size > 0 && ((byteAt b (0)) &&& 0xC0) == 0x80 then some 0
  else
    let skip := if start == 0 then 0 else expectedTailConts b start
    if start + skip ≥ limit then none
    else
      let endExt :=
        if limit < b.size && ((byteAt b (limit)) &&& 0xC0) == 0x80 then
          if limit + 1 < b.size && ((byteAt b (limit + 1)) &&& 0xC0) == 0x80 then
            if limit + 2 < b.size && ((byteAt b (limit + 2)) &&& 0xC0) == 0x80 then limit + 3 else limit + 2
          else limit + 1
        else limit
      Swar.validateUtf8RangeSwar b (start + skip) endExt

private def spawnPass1Loop :
    Nat → Nat → ByteArray → Nat →
    Array (Task (Nat × Nat × XmlLexTrans × XmlLexTrans × Option Nat)) →
    Array (Task (Nat × Nat × XmlLexTrans × XmlLexTrans × Option Nat))
  | 0, _, _, _, acc => acc
  | rem + 1, k, b, step, acc =>
    let cStart := k * step
    let cEnd := if cStart + step ≤ b.size then cStart + step else b.size
    let t := Task.spawn fun () =>
      let utf8Err := validateChunkUtf8 b cStart cEnd
      if h : cStart < cEnd then
        if hb : cEnd ≤ b.size then
          let penult := xmlLexSummarizeBytes b cStart (cEnd - 1)
          let lastByte := b[cEnd - 1]'(by omega)
          let full := penult.comp (XmlLexTrans.ofByte lastByte)
          (cStart, cEnd, penult, full, utf8Err)
        else
          (cStart, cEnd, XmlLexTrans.id, XmlLexTrans.id, utf8Err)
      else
        (cStart, cEnd, XmlLexTrans.id, XmlLexTrans.id, utf8Err)
    spawnPass1Loop rem (k + 1) b step (acc.push t)

/--
Parallel Pass-1 lexical & UTF-8 chunk reducer using `Task.spawn`.
Returns `(chunkBoundaries, finalDocumentState)`.
-/
def xmlLexScanParallel (b : ByteArray) (chunkSize : Nat) : Array ChunkLexBoundary × XmlLexState :=
  let step := if chunkSize == 0 then 65536 else chunkSize
  if b.size == 0 then
    (#[], .content)
  else
    let numChunks := (b.size + step - 1) / step
    let tasks := spawnPass1Loop numChunks 0 b step (Array.emptyWithCapacity numChunks)
    Id.run do
      let mut out : Array ChunkLexBoundary := Array.emptyWithCapacity numChunks
      let mut curState : XmlLexState := .content
      let mut prevPenult : XmlLexState := .ltSeen
      for t in tasks do
        let (cStart, cEnd, penultTrans, fullTrans, utf8Err) := t.get
        out := out.push {
          startOffset := cStart
          endOffset := cEnd
          entryState := curState
          prevPenultState := prevPenult
          utf8Err? := utf8Err
        }
        prevPenult := penultTrans.eval curState
        curState := fullTrans.eval curState
      return (out, curState)

/-! ## Bicyclic Tag-Depth Stack Monoid (`TagStackSummary`) -/

/-- Structural tag-nesting event for the bicyclic stack monoid. -/
inductive TagStackEvent where
  | openTag
  | closeTag
  | selfCloseTag
  deriving Repr, DecidableEq, BEq, Inhabited

/--
Bicyclic monoid element `(closes, opens)` representing `closes` unmatched `</tag>` pops followed by
`opens` unmatched `<tag>` pushes.
-/
structure TagStackSummary where
  closes : Nat := 0
  opens : Nat := 0
  deriving Repr, DecidableEq, BEq, Inhabited

namespace TagStackSummary

/-- Identity summary `(0, 0)`. -/
def empty : TagStackSummary := { closes := 0, opens := 0 }

/-- Associative bicyclic monoid multiplication cancelling matched `a.opens` against `b.closes`. -/
@[inline] def combine (a b : TagStackSummary) : TagStackSummary :=
  if a.opens ≤ b.closes then
    { closes := a.closes + (b.closes - a.opens), opens := b.opens }
  else
    { closes := a.closes, opens := (a.opens - b.closes) + b.opens }

/-- Generator mapping a single `TagStackEvent` into `TagStackSummary`. -/
@[inline] def ofEvent : TagStackEvent → TagStackSummary
  | .openTag => { closes := 0, opens := 1 }
  | .closeTag => { closes := 1, opens := 0 }
  | .selfCloseTag => { closes := 0, opens := 0 }

end TagStackSummary

/-- Summarize a list of `TagStackEvent`s in `TagStackSummary`. -/
def tagStackSummarizeList : List TagStackEvent → TagStackSummary
  | [] => TagStackSummary.empty
  | e :: es => TagStackSummary.combine (TagStackSummary.ofEvent e) (tagStackSummarizeList es)

/-- Summarize partitioned chunks of `TagStackEvent`s in `TagStackSummary`. -/
def tagStackSummarizeChunks : List (List TagStackEvent) → TagStackSummary
  | [] => TagStackSummary.empty
  | c :: cs => TagStackSummary.combine (tagStackSummarizeList c) (tagStackSummarizeChunks cs)

end LakeportXml
