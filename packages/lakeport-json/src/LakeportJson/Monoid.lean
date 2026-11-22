import LakeportJson.Swar
/-!
# `LakeportJson.Monoid` — Lexical Transition Monoid, Bicyclic Bracket Monoid & Parallel Reducer

Provides the algebraic foundations for parallel JSON structural indexing:
1. **3-State Lexical Transition Monoid** (`LexState`, `LexTrans`): summarizes arbitrary byte slices
   without knowing whether the slice starts inside or outside a string literal or after a backslash!
2. **Bicyclic Bracket Stack Monoid** (`StackSummary`): associative `(closes, opens)` cancellation monoid.
3. **SWAR + `Task.spawn` Parallel Chunk Prefix Scanner**: computes exact `LexState` entry states
   for all chunks in parallel using 6-bit register-packed `UInt8` endomorphisms (zero heap allocations).
-/

namespace LakeportJson

/-! ## 1. Three-State String/Escape Automaton & Finite Transformation Monoid -/

/-- String literal lexical state at any byte boundary in RFC 8259 JSON. -/
inductive LexState where
  | outStr : LexState
  | inStr  : LexState
  | escaped : LexState
  deriving Repr, DecidableEq, BEq, Inhabited

/-- Single-byte deterministic transition of the JSON string/escape automaton. -/
@[inline] def lexStep (s : LexState) (b : UInt8) : LexState :=
  match s with
  | .outStr =>
    if b == 0x22 then .inStr else .outStr
  | .inStr =>
    if b == 0x5C then .escaped
    else if b == 0x22 then .outStr
    else .inStr
  | .escaped =>
    .inStr

/-- Sequential multi-byte transition over a `List UInt8`. -/
def lexStepList : LexState → List UInt8 → LexState
  | s, [] => s
  | s, b :: bs => lexStepList (lexStep s b) bs

/--
Endomorphism table `LexState → LexState` represented explicitly as a 3-tuple.
Forms a 27-element associative monoid under left-to-right composition `LexTrans.comp`.
-/
structure LexTrans where
  onOutStr  : LexState
  onInStr   : LexState
  onEscaped : LexState
  deriving Repr, DecidableEq, BEq, Inhabited

namespace LexTrans

/-- Identity transition (`id s = s`). -/
@[inline] def id : LexTrans :=
  { onOutStr := .outStr, onInStr := .inStr, onEscaped := .escaped }

/-- Constant transition of any non-empty run of bytes containing neither `"` nor `\`. -/
@[inline] def plainRun : LexTrans :=
  { onOutStr := .outStr, onInStr := .inStr, onEscaped := .inStr }

/-- Evaluate transition summary `t` on entry state `s`. -/
@[inline] def eval (t : LexTrans) : LexState → LexState
  | .outStr  => t.onOutStr
  | .inStr   => t.onInStr
  | .escaped => t.onEscaped

/-- Left-to-right sequential composition: apply `t1`, then apply `t2`. -/
@[inline] def comp (t1 t2 : LexTrans) : LexTrans :=
  { onOutStr  := t2.eval t1.onOutStr
    onInStr   := t2.eval t1.onInStr
    onEscaped := t2.eval t1.onEscaped }

/-- Transition summary of a single byte `b`. -/
@[inline] def ofByte (b : UInt8) : LexTrans :=
  { onOutStr  := lexStep .outStr b
    onInStr   := lexStep .inStr b
    onEscaped := lexStep .escaped b }

end LexTrans

/-- Reference list homomorphism into `LexTrans` for formal verification. -/
def lexSummarizeList : List UInt8 → LexTrans
  | [] => LexTrans.id
  | b :: bs => LexTrans.comp (LexTrans.ofByte b) (lexSummarizeList bs)

/-- Fold chunk summaries left-to-right over a list of byte chunks. -/
def lexSummarizeChunks (chunks : List (List UInt8)) : LexTrans :=
  chunks.foldl (fun acc c => LexTrans.comp acc (lexSummarizeList c)) LexTrans.id

/-! ### 6-Bit `UInt8`-Packed Unboxed `USize` Fast Summarizer (Zero Heap Allocations) -/

namespace LexFast

@[inline] def idPacked    : UInt8 := 0x24 -- (0) | (1 << 2) | (2 << 4)
@[inline] def plainPacked : UInt8 := 0x14 -- (0) | (1 << 2) | (1 << 4)
@[inline] def quotePacked : UInt8 := 0x11 -- (1) | (0 << 2) | (1 << 4)
@[inline] def bslashPacked : UInt8 := 0x18 -- (0) | (2 << 2) | (1 << 4)

@[inline] def evalPacked (t s : UInt8) : UInt8 :=
  (t >>> (s <<< 1)) &&& 3

@[inline] def compPacked (t1 t2 : UInt8) : UInt8 :=
  evalPacked t2 (t1 &&& 3) |||
  (evalPacked t2 ((t1 >>> 2) &&& 3) <<< 2) |||
  (evalPacked t2 ((t1 >>> 4) &&& 3) <<< 4)

@[inline] def ofBytePacked (b : UInt8) : UInt8 :=
  if b == 0x22 then quotePacked
  else if b == 0x5C then bslashPacked
  else plainPacked

@[inline] def decodeState (v : UInt8) : LexState :=
  if v == 0 then .outStr
  else if v == 1 then .inStr
  else .escaped

@[inline] def unpackTrans (t : UInt8) : LexTrans :=
  { onOutStr  := decodeState (t &&& 3)
    onInStr   := decodeState ((t >>> 2) &&& 3)
    onEscaped := decodeState ((t >>> 4) &&& 3) }

def summarizeLoopU (bs : @& ByteArray) (lim i : USize) (acc : UInt8)
    (hLim : lim.toNat ≤ bs.size) : UInt8 :=
  if hi : i < lim then
    if hGe8 : 8 ≤ lim.toNat then
      if hi8 : i ≤ lim - 8 then
        let w := Swar.readWord8BA bs lim i hLim hGe8 hi8
        if !Swar.wordHasQuoteOrBackslash w then
          summarizeLoopU bs lim (i + 8) (compPacked acc plainPacked) hLim
        else
          let b := Swar.ugetBA bs lim i hLim hi
          summarizeLoopU bs lim (i + 1) (compPacked acc (ofBytePacked b)) hLim
      else
        let b := Swar.ugetBA bs lim i hLim hi
        summarizeLoopU bs lim (i + 1) (compPacked acc (ofBytePacked b)) hLim
    else
      let b := Swar.ugetBA bs lim i hLim hi
      summarizeLoopU bs lim (i + 1) (compPacked acc (ofBytePacked b)) hLim
  else acc
termination_by lim.toNat - i.toNat
decreasing_by
  · exact Swar.usize_step8 hGe8 hi8
  · exact Swar.usize_step1 hi
  · exact Swar.usize_step1 hi
  · exact Swar.usize_step1 hi

end LexFast

def lexSummarizeSliceLoop (bs : ByteArray) (fuel pos limit : Nat) (acc : LexTrans) : LexTrans :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    if pos ≥ limit then
      acc
    else if pos + 8 ≤ limit && !Swar.wordHasQuoteOrBackslash (Swar.readWord64LE bs pos) then
      lexSummarizeSliceLoop bs fuel (pos + 8) limit (LexTrans.comp acc LexTrans.plainRun)
    else if h : pos < bs.size then
      lexSummarizeSliceLoop bs fuel (pos + 1) limit (LexTrans.comp acc (LexTrans.ofByte bs[pos]))
    else acc

@[inline] def lexSummarizeSliceFast (bs : ByteArray) (start stop : Nat) : LexTrans :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then
    LexTrans.id
  else if _hFit : limit < USize.size then
    let limU : USize := USize.ofNat limit
    have hLim : limU.toNat ≤ bs.size :=
      Nat.le_trans USize.toNat_ofNat_le (Nat.min_le_right stop bs.size)
    let packed := LexFast.summarizeLoopU bs limU (USize.ofNat start) LexFast.idPacked hLim
    LexFast.unpackTrans packed
  else
    lexSummarizeSliceLoop bs (limit - start) start limit LexTrans.id

/--
SWAR-accelerated `LexTrans` summarizer over `bs[start .. stop)`.
Processes 8 bytes in a single step whenever no `"` (`0x22`) or `\` (`0x5C`) occurs in the 64-bit word!
-/
@[implemented_by lexSummarizeSliceFast, inline]
def lexSummarizeSlice (bs : ByteArray) (start stop : Nat) : LexTrans :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then LexTrans.id
  else lexSummarizeSliceLoop bs (limit - start) start limit LexTrans.id

/-! ## 2. Bicyclic Bracket Stack Monoid (`StackSummary`) -/

/--
Unmatched closing and opening bracket counts `(closes, opens)` after internal cancellation.
Forms the bicyclic monoid under `StackSummary.combine`.
-/
structure StackSummary where
  closes : Nat
  opens  : Nat
  deriving Repr, DecidableEq, BEq, Inhabited

namespace StackSummary

def empty : StackSummary := { closes := 0, opens := 0 }

/-- Associative bicyclic cancellation of adjacent `(closes, opens)` summaries. -/
@[inline] def combine (a b : StackSummary) : StackSummary :=
  if a.opens ≤ b.closes then
    { closes := a.closes + (b.closes - a.opens), opens := b.opens }
  else
    { closes := a.closes, opens := b.opens + (a.opens - b.closes) }

/-- Single unquoted byte contribution (`{`/`[` opens, `}`/`]` closes). -/
@[inline] def ofUnquotedByte (b : UInt8) : StackSummary :=
  if b == 0x7B || b == 0x5B then
    { closes := 0, opens := 1 }
  else if b == 0x7D || b == 0x5D then
    { closes := 1, opens := 0 }
  else
    empty

end StackSummary

/-- Reference list homomorphism of unquoted bytes into `StackSummary`. -/
def stackSummarizeList : List UInt8 → StackSummary
  | [] => StackSummary.empty
  | b :: bs => StackSummary.combine (StackSummary.ofUnquotedByte b) (stackSummarizeList bs)

/-- Fold `StackSummary` across a list of byte chunks. -/
def stackSummarizeChunks (chunks : List (List UInt8)) : StackSummary :=
  chunks.foldl (fun acc c => StackSummary.combine acc (stackSummarizeList c)) StackSummary.empty

/-! ## 3. Parallel Chunk Schedule & Prefix Reducer -/

/-- Descriptor for a scheduled slice `[start, stop)` with its resolved entry `LexState`. -/
structure ChunkSpan where
  start      : Nat
  stop       : Nat
  entryState : LexState
  deriving Repr, DecidableEq, BEq, Inhabited

def spawnLexTasksLoop (bs : ByteArray) (step total : Nat) (fuel idx numChunks : Nat)
    (acc : Array (Nat × Nat × Task LexTrans)) : Array (Nat × Nat × Task LexTrans) :=
  match fuel with
  | 0 => acc
  | fuel + 1 =>
    if idx < numChunks then
      let s := idx * step
      let e := Nat.min (s + step) total
      let t := Task.spawn fun _ => lexSummarizeSlice bs s e
      spawnLexTasksLoop bs step total fuel (idx + 1) numChunks (acc.push (s, e, t))
    else
      acc

def collectLexSpansLoop (tasks : Array (Nat × Nat × Task LexTrans)) (fuel idx : Nat)
    (curState : LexState) (spans : Array ChunkSpan) : Array ChunkSpan × LexState :=
  match fuel with
  | 0 => (spans, curState)
  | fuel + 1 =>
    if h : idx < tasks.size then
      let (s, e, t) := tasks[idx]
      let nextState := t.get.eval curState
      collectLexSpansLoop tasks fuel (idx + 1) nextState
        (spans.push { start := s, stop := e, entryState := curState })
    else
      (spans, curState)

/--
Pass 1 of the two-pass parallel structural scanner:
Splits `bs` into chunks of `max 1 chunkSize` bytes, computes `LexTrans` per chunk concurrently
via `Task.spawn`, and resolves exact `entryState` for every chunk via monoid prefix evaluation.
Returns `(spans, finalState)`.
-/
def resolveChunksParallel (bs : ByteArray) (chunkSize : Nat) : Array ChunkSpan × LexState :=
  let total := bs.size
  if total == 0 then
    (#[], .outStr)
  else
    let step := if chunkSize == 0 then 1 else chunkSize
    let numChunks := (total + step - 1) / step
    let tasks := spawnLexTasksLoop bs step total numChunks 0 numChunks (Array.mkEmpty numChunks)
    collectLexSpansLoop tasks tasks.size 0 .outStr (Array.mkEmpty numChunks)

end LakeportJson
