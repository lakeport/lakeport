import LakeportJson.Types
import LakeportJson.Swar
import LakeportJson.Monoid
import LakeportJson.Parser
/-!
# `LakeportJson.Stream` — Incremental Non-Blocking `JsonStream`, `JsonChunkParser` & Parallel NDJSON

Supports:
- **`JsonStream`**: `O(N)` non-blocking incremental decoder for NDJSON, HTTP chunked streams,
  concatenated JSON values, and SSE `data:` payloads across arbitrary byte boundaries.
- **`JsonChunkParser`**: bounded-slice cooperative step parser so event loops never block on huge payloads.
- **`Json.parseLinesParallel`**: multi-core `Task.spawn` NDJSON / JSONL batch parser with exact global
  `(offset, line, col)` error attribution.
-/

namespace LakeportJson

/-- Active frame classification inside `JsonStream`. -/
inductive StreamFrameKind where
  | none
  | container
  | quoted
  | scalar
  deriving Repr, DecidableEq, BEq, Inhabited

/--
Incremental non-blocking JSON frame decoder.
Tracks `(scanPos, lexState, depth)` across `pushBytes` calls so partial frames are never re-scanned.
-/
structure JsonStream where
  buffer       : ByteArray
  frameStart   : Nat
  scanPos      : Nat
  lexState     : LexState
  depth        : Nat
  frameKind    : StreamFrameKind
  consumedBase : Nat
  deriving Inhabited

instance : Repr JsonStream where
  reprPrec s _ :=
    s!"<JsonStream buffered={s.buffer.size} scanPos={s.scanPos} depth={s.depth}>"

namespace JsonStream

/-- Fresh empty `JsonStream`. -/
def empty : JsonStream :=
  { buffer := ByteArray.empty
    frameStart := 0
    scanPos := 0
    lexState := .outStr
    depth := 0
    frameKind := .none
    consumedBase := 0 }

/-- True if no partial frame is currently buffered. -/
@[inline] def isIdle (s : JsonStream) : Bool :=
  s.frameKind == .none

/-- Adjust a `JsonError` byte offset by adding `baseOffset` from previously consumed stream bytes. -/
@[inline] def rebaseError (baseOffset : Nat) (e : JsonError) : JsonError :=
  { e with offset := baseOffset + e.offset }

/--
Feed an arbitrary `ByteArray` chunk into `s`, returning the updated `JsonStream` and all
complete `Json` frames decoded so far. Safe on 1-byte chunks splitting UTF-8 or `\uXXXX` escapes.
-/
def pushBytes (s : JsonStream) (chunk : ByteArray) : Except JsonError (JsonStream × Array Json) := Id.run do
  if chunk.size == 0 then
    return .ok (s, #[])
  let buf :=
    if s.buffer.size == 0 then chunk
    else ByteArray.copySlice chunk 0 s.buffer s.buffer.size chunk.size false
  let total := buf.size
  let mut pos := s.scanPos
  let mut fStart := s.frameStart
  let mut lex := s.lexState
  let mut depth := s.depth
  let mut kind := s.frameKind
  let mut emitted : Array Json := #[]
  let maxSteps := (total - pos) * 2 + 4

  for _ in [0:maxSteps] do
    if pos ≥ total then
      break
    match kind with
    | .none =>
      pos := Swar.skipWhitespace buf pos total
      if pos ≥ total then
        fStart := pos
        break
      let b := (byteAt buf pos)
      if b == 0x7B || b == 0x5B then
        fStart := pos
        kind := .container
        depth := 1
        lex := .outStr
        pos := pos + 1
      else if b == 0x22 then
        fStart := pos
        kind := .quoted
        depth := 0
        lex := .inStr
        pos := pos + 1
      else if b == 0x7D || b == 0x5D || b == 0x3A || b == 0x2C then
        let err := JsonError.atOffset buf pos .unexpectedToken
        return .error (rebaseError s.consumedBase err)
      else
        fStart := pos
        kind := .scalar
        depth := 0
        lex := .outStr
        pos := pos + 1

    | .quoted =>
      if lex == .inStr then
        let jump := Swar.scanSafeStringRun buf pos total
        if jump > pos then
          pos := jump
      if pos < total then
        lex := lexStep lex ((byteAt buf pos))
        pos := pos + 1
        if lex == .outStr then
          let frameBytes := buf.extract fStart pos
          match Json.parseBytes frameBytes with
          | .error e => return .error (rebaseError (s.consumedBase + fStart) e)
          | .ok val =>
            emitted := emitted.push val
            kind := .none
            fStart := pos

    | .container =>
      if lex == .inStr then
        let jump := Swar.scanSafeStringRun buf pos total
        if jump > pos then
          pos := jump
        if pos < total then
          lex := lexStep .inStr ((byteAt buf pos))
          pos := pos + 1
      else if lex == .escaped then
        lex := .inStr
        pos := pos + 1
      else
        let b := (byteAt buf pos)
        pos := pos + 1
        if b == 0x22 then
          lex := .inStr
        else if b == 0x7B || b == 0x5B then
          depth := depth + 1
        else if b == 0x7D || b == 0x5D then
          depth := depth - 1
          if depth == 0 then
            let frameBytes := buf.extract fStart pos
            match Json.parseBytes frameBytes with
            | .error e => return .error (rebaseError (s.consumedBase + fStart) e)
            | .ok val =>
              emitted := emitted.push val
              kind := .none
              fStart := pos

    | .scalar =>
      let b := (byteAt buf pos)
      if Swar.isWsByte b || b == 0x7B || b == 0x5B || b == 0x22 then
        let frameBytes := buf.extract fStart pos
        match Json.parseBytes frameBytes with
        | .error e => return .error (rebaseError (s.consumedBase + fStart) e)
        | .ok val =>
          emitted := emitted.push val
          kind := .none
          fStart := pos
      else
        pos := pos + 1

  -- Compact buffer once per `pushBytes` call
  if kind == .none then
    return .ok ({
      buffer := ByteArray.empty
      frameStart := 0
      scanPos := 0
      lexState := .outStr
      depth := 0
      frameKind := .none
      consumedBase := s.consumedBase + total
    }, emitted)
  else if fStart == 0 then
    return .ok ({
      buffer := buf
      frameStart := 0
      scanPos := pos
      lexState := lex
      depth := depth
      frameKind := kind
      consumedBase := s.consumedBase
    }, emitted)
  else
    let remBuf := buf.extract fStart total
    return .ok ({
      buffer := remBuf
      frameStart := 0
      scanPos := pos - fStart
      lexState := lex
      depth := depth
      frameKind := kind
      consumedBase := s.consumedBase + fStart
    }, emitted)

/-- Feed a UTF-8 `String` chunk into `s`. -/
@[inline] def push (s : JsonStream) (chunk : String) : Except JsonError (JsonStream × Array Json) :=
  s.pushBytes chunk.toUTF8

/--
Feed a Server-Sent Events (`SSE`) line into `s`.
Lines starting with `"data:"` push their payload followed by `"\n"`; comment/metadata lines are ignored.
-/
def pushSseLine (s : JsonStream) (line : String) : Except JsonError (JsonStream × Array Json) :=
  if line.startsWith "data:" then
    let payload := (line.drop 5).toString
    let withNl := (payload ++ "\n").toUTF8
    s.pushBytes withNl
  else
    .ok (s, #[])

/--
Signal end-of-stream (`EOF`), flushing any pending trailing scalar/frame and verifying
no unclosed string or container remains.
-/
def finish (s : JsonStream) : Except JsonError (Array Json) :=
  match s.frameKind with
  | .none => .ok #[]
  | _ =>
    let rem := s.buffer.extract s.frameStart s.buffer.size
    let wsEnd := Swar.skipWhitespace rem 0 rem.size
    if wsEnd == rem.size then
      .ok #[]
    else
      match Json.parseBytes rem with
      | .ok val => .ok #[val]
      | .error e => .error (rebaseError (s.consumedBase + s.frameStart) e)

end JsonStream

/-! ## Cooperative Bounded-Slice `JsonChunkParser` -/

/--
Cooperative bounded-budget JSON stream parser over a `ByteArray`.
Each call to `step maxBytes` processes at most `maxBytes` bytes so UI/event-loop callers never stall.
-/
structure JsonChunkParser where
  input        : ByteArray
  cursorOffset : Nat
  stream       : JsonStream
  finished     : Bool
  deriving Inhabited

namespace JsonChunkParser

/-- Initialize a cooperative parser over `input`. -/
def init (input : ByteArray) : JsonChunkParser :=
  { input, cursorOffset := 0, stream := JsonStream.empty, finished := false }

/-- True when all input bytes have been consumed and `finish` has completed. -/
@[inline] def isDone (p : JsonChunkParser) : Bool :=
  p.finished

/--
Advance parsing by at most `maxBytes` bytes (minimum 1 byte), returning
`(nextParser, emittedFrames, isDone)`.
-/
def step (p : JsonChunkParser) (maxBytes : Nat := 16384) :
    Except JsonError (JsonChunkParser × Array Json × Bool) := do
  if p.finished then
    return (p, #[], true)
  let budget := if maxBytes == 0 then 1 else maxBytes
  let total := p.input.size
  if p.cursorOffset ≥ total then
    let tail ← p.stream.finish
    let doneState : JsonChunkParser :=
      { p with stream := JsonStream.empty, finished := true }
    return (doneState, tail, true)
  let nextOff := Nat.min (p.cursorOffset + budget) total
  let slice := p.input.extract p.cursorOffset nextOff
  let (stream', batch) ← p.stream.pushBytes slice
  if nextOff ≥ total then
    let tail ← stream'.finish
    let all := if tail.size == 0 then batch else batch ++ tail
    let doneState : JsonChunkParser :=
      { input := p.input, cursorOffset := total, stream := JsonStream.empty, finished := true }
    return (doneState, all, true)
  else
    let nextState : JsonChunkParser :=
      { input := p.input, cursorOffset := nextOff, stream := stream', finished := false }
    return (nextState, batch, false)

end JsonChunkParser

/-! ## Parallel NDJSON / JSON-Lines Batch Parser -/

namespace StreamInternal

/-- Byte range and starting line number of one NDJSON chunk for parallel line parsing. -/
structure LineChunkSpec where
  startByte : Nat
  stopByte  : Nat
  startLine : Nat
  deriving Inhabited

/-- Partition `b` on `\n` boundaries into chunks of at least `minChunkBytes` bytes. -/
def partitionLineChunks (b : ByteArray) (minChunkBytes : Nat) : Array LineChunkSpec := Id.run do
  let total := b.size
  if total == 0 then
    return #[]
  let target := if minChunkBytes == 0 then 1 else minChunkBytes
  let mut specs : Array LineChunkSpec := #[]
  let mut chunkStart : Nat := 0
  let mut chunkStartLine : Nat := 1
  let mut curLine : Nat := 1
  for i in [0:total] do
    if (byteAt b i) == 0x0A then
      curLine := curLine + 1
      let nextPos := i + 1
      if nextPos - chunkStart ≥ target && nextPos < total then
        specs := specs.push { startByte := chunkStart, stopByte := nextPos, startLine := chunkStartLine }
        chunkStart := nextPos
        chunkStartLine := curLine
  if chunkStart < total then
    specs := specs.push { startByte := chunkStart, stopByte := total, startLine := chunkStartLine }
  return specs

/-- Parse all non-blank NDJSON lines inside `[spec.startByte, spec.stopByte)`. -/
def parseLineRange (b : ByteArray) (spec : LineChunkSpec) : Except JsonError (Array Json) := Id.run do
  let mut out : Array Json := #[]
  let mut lineStart := spec.startByte
  let mut lineNo := spec.startLine
  let stop := spec.stopByte
  for i in [spec.startByte : stop] do
    if (byteAt b i) == 0x0A then
      let lineEnd := if i > lineStart && (byteAt b (i - 1)) == 0x0D then i - 1 else i
      let nonWs := Swar.skipWhitespace b lineStart lineEnd
      if nonWs < lineEnd then
        let slice := b.extract lineStart lineEnd
        match Json.parseBytes slice with
        | .ok v => out := out.push v
        | .error e =>
          return .error {
            e with
            offset := lineStart + e.offset
            line := lineNo + e.line - 1
          }
      lineStart := i + 1
      lineNo := lineNo + 1
  if lineStart < stop then
    let lineEnd := if stop > lineStart && (byteAt b (stop - 1)) == 0x0D then stop - 1 else stop
    let nonWs := Swar.skipWhitespace b lineStart lineEnd
    if nonWs < lineEnd then
      let slice := b.extract lineStart lineEnd
      match Json.parseBytes slice with
      | .ok v => out := out.push v
      | .error e =>
        return .error {
          e with
          offset := lineStart + e.offset
          line := lineNo + e.line - 1
        }
  return .ok out

end StreamInternal

namespace Json

/--
Parse newline-delimited JSON (`NDJSON` / `JSONL`) in parallel across CPU cores via `Task.spawn`.
Blank/whitespace-only lines are skipped; malformed lines report exact document-global `(offset, line, col)`.
-/
def parseLinesParallel (b : ByteArray) (minChunkBytes : Nat := 16384) : Except JsonError (Array Json) := Id.run do
  let specs := StreamInternal.partitionLineChunks b minChunkBytes
  if specs.size == 0 then
    return .ok #[]
  if h : specs.size = 1 then
    return StreamInternal.parseLineRange b (specs[0]'(by omega))
  let mut tasks : Array (Task (Except JsonError (Array Json))) := Array.mkEmpty specs.size
  for spec in specs do
    tasks := tasks.push (Task.spawn fun _ => StreamInternal.parseLineRange b spec)
  let mut totalCount : Nat := 0
  let mut batches : Array (Array Json) := Array.mkEmpty tasks.size
  for t in tasks do
    match t.get with
    | .error e => return .error e
    | .ok batchArr =>
      totalCount := totalCount + batchArr.size
      batches := batches.push batchArr
  let mut combined : Array Json := Array.mkEmpty totalCount
  for batchArr in batches do
    combined := combined ++ batchArr
  return .ok combined

end Json

end LakeportJson
