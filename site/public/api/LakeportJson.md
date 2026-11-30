# LakeportJson API Reference

> Generated directly from Lean 4.35 `Lean.Environment` declarations by `tools/api-docs/generate.sh`.
> Do not edit by hand; update docstrings in the Lean sources and run `bash tools/api-docs/generate.sh`.

**Modules:** `LakeportJson.Types`, `LakeportJson.Codec`, `LakeportJson.Parser`, `LakeportJson.Serializer`, `LakeportJson.Tape`, `LakeportJson.Stream`, `LakeportJson.Monoid`, `LakeportJson.Swar`, `LakeportJson.Laws`
**Public declarations:** 365 API declarations, 52 theorems/proofs

## Namespaces

- `Array.uget` (0 API, 1 proofs)
- `LakeportJson` (57 API, 20 proofs)
- `LakeportJson.Json` (35 API, 0 proofs)
- `LakeportJson.JsonChunkParser` (3 API, 0 proofs)
- `LakeportJson.JsonCursor` (26 API, 0 proofs)
- `LakeportJson.JsonCursor.decodeScalarNodeFast` (0 API, 1 proofs)
- `LakeportJson.JsonCursor.decodeTapeKeyST` (0 API, 1 proofs)
- `LakeportJson.JsonError` (4 API, 0 proofs)
- `LakeportJson.JsonNumber` (15 API, 0 proofs)
- `LakeportJson.JsonStream` (7 API, 0 proofs)
- `LakeportJson.JsonTape` (7 API, 0 proofs)
- `LakeportJson.LexFast` (10 API, 0 proofs)
- `LakeportJson.LexState` (0 API, 1 proofs)
- `LakeportJson.LexTrans` (5 API, 5 proofs)
- `LakeportJson.NumberProofs` (0 API, 1 proofs)
- `LakeportJson.Parser` (16 API, 0 proofs)
- `LakeportJson.Parser.FastDom` (31 API, 0 proofs)
- `LakeportJson.Parser.FastDom.fastExtractClean` (0 API, 1 proofs)
- `LakeportJson.Parser.FastDom.parseKeyCachedST` (0 API, 1 proofs)
- `LakeportJson.Parser.FastDom.parseNumST` (0 API, 1 proofs)
- `LakeportJson.Parser.FastDom.parseStrST` (0 API, 1 proofs)
- `LakeportJson.Parser.FastDom.readHex4Str` (0 API, 1 proofs)
- `LakeportJson.Serializer` (23 API, 0 proofs)
- `LakeportJson.Serializer.FastSer` (12 API, 0 proofs)
- `LakeportJson.StackSummary` (3 API, 0 proofs)
- `LakeportJson.StreamFrameKind` (0 API, 1 proofs)
- `LakeportJson.StreamInternal` (3 API, 0 proofs)
- `LakeportJson.Swar` (38 API, 7 proofs)
- `LakeportJson.Swar.scanSafeRunBA` (0 API, 1 proofs)
- `LakeportJson.Swar.scanSafeRunStr` (0 API, 2 proofs)
- `LakeportJson.Swar.skipWsFastBA` (0 API, 1 proofs)
- `LakeportJson.Swar.skipWsFastStr` (0 API, 1 proofs)
- `LakeportJson.Swar.ugetBA` (0 API, 1 proofs)
- `LakeportJson.Swar.ugetS` (0 API, 1 proofs)
- `LakeportJson.TapeInternal` (70 API, 0 proofs)
- `LakeportJson.TapeInternal.scanNumberEndBA` (0 API, 1 proofs)
- `LakeportJson.TapeInternal.scanStrEndBA` (0 API, 1 proofs)

## Namespace `Array.uget`

<details>
<summary>Proofs / Theorems in `Array.uget` (1)</summary>

- **`Array.uget.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem Array.uget.congr_simp : ∀ {α : Type u} (xs xs_1 : Array α) (e_xs : xs = xs_1) (i i_1 : USize) (e_i : i = i_1) (h : i.toNat < xs.size), xs.uget i h = xs_1.uget i_1 ⋯
  ```

</details>

## Namespace `LakeportJson`

### `LakeportJson.LexTrans` (structure)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:41`

```lean
structure LakeportJson.LexTrans : Type
```

Endomorphism table `LexState → LexState` represented explicitly as a 3-tuple.
Forms a 27-element associative monoid under left-to-right composition `LexTrans.comp`.

**Fields:**

- `onOutStr` : `LakeportJson.LexTrans → LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:46`)
- `onInStr` : `LakeportJson.LexTrans → LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:47`)
- `onEscaped` : `LakeportJson.LexTrans → LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:48`)

### `LakeportJson.StackSummary` (structure)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:186`

```lean
structure LakeportJson.StackSummary : Type
```

Unmatched closing and opening bracket counts `(closes, opens)` after internal cancellation.
Forms the bicyclic monoid under `StackSummary.combine`.

**Fields:**

- `closes` : `LakeportJson.StackSummary → Nat` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:191`)
- `opens` : `LakeportJson.StackSummary → Nat` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:192`)

### `LakeportJson.ChunkSpan` (structure)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:228`

```lean
structure LakeportJson.ChunkSpan : Type
```

Descriptor for a scheduled slice `[start, stop)` with its resolved entry `LexState`.

**Fields:**

- `start` : `LakeportJson.ChunkSpan → Nat` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:230`)
- `stop` : `LakeportJson.ChunkSpan → Nat` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:231`)
- `entryState` : `LakeportJson.ChunkSpan → LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:232`)

### `LakeportJson.JsonStream` (structure)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:26`

```lean
structure LakeportJson.JsonStream : Type
```

Incremental non-blocking JSON frame decoder.
Tracks `(scanPos, lexState, depth)` across `pushBytes` calls so partial frames are never re-scanned.

**Fields:**

- `buffer` : `LakeportJson.JsonStream → ByteArray` (`packages/lakeport-json/src/LakeportJson/Stream.lean:31`)
- `frameStart` : `LakeportJson.JsonStream → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:32`)
- `scanPos` : `LakeportJson.JsonStream → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:33`)
- `lexState` : `LakeportJson.JsonStream → LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Stream.lean:34`)
- `depth` : `LakeportJson.JsonStream → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:35`)
- `frameKind` : `LakeportJson.JsonStream → LakeportJson.StreamFrameKind` (`packages/lakeport-json/src/LakeportJson/Stream.lean:36`)
- `consumedBase` : `LakeportJson.JsonStream → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:37`)

### `LakeportJson.JsonChunkParser` (structure)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:244`

```lean
structure LakeportJson.JsonChunkParser : Type
```

Cooperative bounded-budget JSON stream parser over a `ByteArray`.
Each call to `step maxBytes` processes at most `maxBytes` bytes so UI/event-loop callers never stall.

**Fields:**

- `input` : `LakeportJson.JsonChunkParser → ByteArray` (`packages/lakeport-json/src/LakeportJson/Stream.lean:249`)
- `cursorOffset` : `LakeportJson.JsonChunkParser → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:250`)
- `stream` : `LakeportJson.JsonChunkParser → LakeportJson.JsonStream` (`packages/lakeport-json/src/LakeportJson/Stream.lean:251`)
- `finished` : `LakeportJson.JsonChunkParser → Bool` (`packages/lakeport-json/src/LakeportJson/Stream.lean:252`)

### `LakeportJson.JsonTape` (structure)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1110`

```lean
structure LakeportJson.JsonTape : Type
```

Flat `Array UInt32` structural index over an immutable UTF-8 `ByteArray` (`2` unboxed `UInt32` words per node).
Container headers store jump indices so `JsonCursor` skips arbitrarily large subtrees in `O(1)`.

**Fields:**

- `source` : `LakeportJson.JsonTape → ByteArray` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1115`)
- `nodes` : `LakeportJson.JsonTape → Array UInt32` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1116`)

### `LakeportJson.JsonCursor` (structure)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1122`

```lean
structure LakeportJson.JsonCursor : Type
```

Lightweight `(JsonTape, logicalNodeIndex)` cursor for zero-copy traversal.

**Fields:**

- `tape` : `LakeportJson.JsonCursor → LakeportJson.JsonTape` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1124`)
- `idx` : `LakeportJson.JsonCursor → Nat` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1125`)

### `LakeportJson.JsonError` (structure)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:47`

```lean
structure LakeportJson.JsonError : Type
```

Structured JSON error with exact 0-based byte `offset` and 1-based `(line, col)`.

**Fields:**

- `kind` : `LakeportJson.JsonError → LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:49`)
- `message` : `LakeportJson.JsonError → String` (`packages/lakeport-json/src/LakeportJson/Types.lean:50`)
- `offset` : `LakeportJson.JsonError → Nat` (`packages/lakeport-json/src/LakeportJson/Types.lean:51`)
- `line` : `LakeportJson.JsonError → Nat` (`packages/lakeport-json/src/LakeportJson/Types.lean:52`)
- `col` : `LakeportJson.JsonError → Nat` (`packages/lakeport-json/src/LakeportJson/Types.lean:53`)

### `LakeportJson.JsonNumber` (structure)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:94`

```lean
structure LakeportJson.JsonNumber : Type
```

Lossless base-10 JSON number representing `mantissa * 10 ^ (-exponent)`.
Zero `Float` dependence guarantees bit-identical semantics on `wasm32` and 64-bit targets.

**Fields:**

- `mantissa` : `LakeportJson.JsonNumber → Int` (`packages/lakeport-json/src/LakeportJson/Types.lean:99`)
- `exponent` : `LakeportJson.JsonNumber → Nat` (`packages/lakeport-json/src/LakeportJson/Types.lean:100`)

### `LakeportJson.ToJson` (class)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:14`

```lean
class LakeportJson.ToJson : Type u → Type u
```

Typeclass for encoding values of type `α` into `Json`.

**Fields:**

- `toJson` : `{α : Type u} → [self : LakeportJson.ToJson α] → α → LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Codec.lean:16`)

### `LakeportJson.FromJson` (class)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:18`

```lean
class LakeportJson.FromJson : Type u → Type u
```

Typeclass for decoding values of type `α` from `Json` with structured `JsonError` diagnostics.

**Fields:**

- `fromJson` : `{α : Type u} → [self : LakeportJson.FromJson α] → LakeportJson.Json → Except LakeportJson.JsonError α` (`packages/lakeport-json/src/LakeportJson/Codec.lean:20`)

### `LakeportJson.JsonCodec` (class)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:22`

```lean
class LakeportJson.JsonCodec : Type u → Type u
```

Bundled bidirectional JSON codec.

### `LakeportJson.LawfulJsonCodec` (class)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:27`

```lean
class LakeportJson.LawfulJsonCodec : (α : Type u) → [LakeportJson.ToJson α] → [LakeportJson.FromJson α] → Prop
```

Proposition asserting that decoding any encoded value of type `α` recovers the exact value:
`FromJson.fromJson (ToJson.toJson x) = .ok x`.

**Fields:**

- `fromJson_toJson` : `∀ {α : Type u} {inst : LakeportJson.ToJson α} {inst_1 : LakeportJson.FromJson α} [self : LakeportJson.LawfulJsonCodec α] (x : α), LakeportJson.FromJson.fromJson (LakeportJson.ToJson.toJson x) = Except.ok x` (`packages/lakeport-json/src/LakeportJson/Codec.lean:32`)

### `LakeportJson.LexState` (inductive)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:17`

```lean
inductive LakeportJson.LexState : Type
```

String literal lexical state at any byte boundary in RFC 8259 JSON.

**Constructors:**

- `outStr` : `LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:19`)
- `inStr` : `LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:20`)
- `escaped` : `LakeportJson.LexState` (`packages/lakeport-json/src/LakeportJson/Monoid.lean:21`)

### `LakeportJson.StreamFrameKind` (inductive)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:18`

```lean
inductive LakeportJson.StreamFrameKind : Type
```

Active frame classification inside `JsonStream`.

**Constructors:**

- `none` : `LakeportJson.StreamFrameKind` (`packages/lakeport-json/src/LakeportJson/Stream.lean:20`)
- `container` : `LakeportJson.StreamFrameKind` (`packages/lakeport-json/src/LakeportJson/Stream.lean:21`)
- `quoted` : `LakeportJson.StreamFrameKind` (`packages/lakeport-json/src/LakeportJson/Stream.lean:22`)
- `scalar` : `LakeportJson.StreamFrameKind` (`packages/lakeport-json/src/LakeportJson/Stream.lean:23`)

### `LakeportJson.JsonErrorKind` (inductive)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:10`

```lean
inductive LakeportJson.JsonErrorKind : Type
```

Specific category of JSON lexical, grammatical, UTF-8, or schema/codec error.

**Constructors:**

- `unexpectedEof` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:12`)
- `unexpectedToken` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:13`)
- `trailingBytes` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:14`)
- `invalidEscape` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:15`)
- `invalidUnicodeEscape` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:16`)
- `loneSurrogate` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:17`)
- `unescapedControlChar` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:18`)
- `invalidUtf8` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:19`)
- `invalidNumber` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:20`)
- `numberOutOfRange` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:21`)
- `maxDepthExceeded` : `LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:22`)
- `missingField` : `String → LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:23`)
- `indexOutOfBounds` : `Nat → Nat → LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:24`)
- `typeMismatch` : `String → String → LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:25`)
- `custom` : `String → LakeportJson.JsonErrorKind` (`packages/lakeport-json/src/LakeportJson/Types.lean:26`)

### `LakeportJson.Json` (inductive)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:423`

```lean
inductive LakeportJson.Json : Type
```

RFC 8259 JSON value AST.

**Constructors:**

- `null` : `LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Types.lean:425`)
- `bool` : `Bool → LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Types.lean:426`)
- `num` : `LakeportJson.JsonNumber → LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Types.lean:427`)
- `str` : `String → LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Types.lean:428`)
- `arr` : `Array LakeportJson.Json → LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Types.lean:429`)
- `obj` : `Array (String × LakeportJson.Json) → LakeportJson.Json` (`packages/lakeport-json/src/LakeportJson/Types.lean:430`)

### `LakeportJson.toJson` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:36`

```lean
def LakeportJson.toJson : {α : Type u} → [LakeportJson.ToJson α] → α → LakeportJson.Json
```

Encode `x : α` into a `Json` AST value using `[ToJson α]`.

### `LakeportJson.fromJson` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:40`

```lean
def LakeportJson.fromJson : {α : Type u} → [LakeportJson.FromJson α] → LakeportJson.Json → Except LakeportJson.JsonError α
```

Decode a `Json` AST value into `α` using `[FromJson α]`.

### `LakeportJson.encodeJson` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:44`

```lean
def LakeportJson.encodeJson : {α : Type u} → [LakeportJson.ToJson α] → α → String
```

Encode `x : α` directly to a compact RFC 8259 JSON `String`.

### `LakeportJson.encodeJsonBytes` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:48`

```lean
def LakeportJson.encodeJsonBytes : {α : Type u} → [LakeportJson.ToJson α] → α → ByteArray
```

Encode `x : α` directly to compact UTF-8 `ByteArray`.

### `LakeportJson.decodeJson` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:52`

```lean
def LakeportJson.decodeJson : {α : Type} → [LakeportJson.FromJson α] → String → Except LakeportJson.JsonError α
```

Parse `s : String` as RFC 8259 JSON and decode into `α`.

### `LakeportJson.decodeJsonBytes` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:57`

```lean
def LakeportJson.decodeJsonBytes : {α : Type} → [LakeportJson.FromJson α] → ByteArray → Except LakeportJson.JsonError α
```

Parse `b : ByteArray` as RFC 8259 JSON and decode into `α`.

### `LakeportJson.decodeJsonAs` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:62`

```lean
def LakeportJson.decodeJsonAs : (α : Type) → [LakeportJson.FromJson α] → String → Except LakeportJson.JsonError α
```

Explicit-type variant of `decodeJson` (`decodeJsonAs MyType raw`).

### `LakeportJson.decodeJsonBytesAs` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:66`

```lean
def LakeportJson.decodeJsonBytesAs : (α : Type) → [LakeportJson.FromJson α] → ByteArray → Except LakeportJson.JsonError α
```

Explicit-type variant of `decodeJsonBytes` (`decodeJsonBytesAs MyType bytes`).

### `LakeportJson.isOptionEscaped` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:178`

```lean
def LakeportJson.isOptionEscaped : LakeportJson.Json → Bool
```

Detects payloads that would collide with `none` (`Json.null`) or an escaped `$some` wrapper,
allowing `some 42 -> 42`, `some "hi" -> "hi"`, `none -> null`, while preserving injectivity
for nested options `Option (Option α)` and `Option Unit`.

### `LakeportJson.encodeOptionPayload` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:192`

```lean
def LakeportJson.encodeOptionPayload : LakeportJson.Json → LakeportJson.Json
```

Wrap `j` in `{"$some": j}` only when `isOptionEscaped j` is true, preserving injective `Option` encoding.

### `LakeportJson.decodeOptionPayload` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:196`

```lean
def LakeportJson.decodeOptionPayload : LakeportJson.Json → Option LakeportJson.Json
```

Inverse of `encodeOptionPayload`: returns `none` for `.null` and unwraps `{"$some": v}` if escaped.

### `LakeportJson.decodeJsonList` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:220`

```lean
def LakeportJson.decodeJsonList : {α : Type u} →
  [LakeportJson.FromJson α] → List LakeportJson.Json → Except LakeportJson.JsonError (List α)
```

Total list element decoder with structured index context on error.

### `LakeportJson.verifiedSampleJson` (def)

- **Module:** `LakeportJson.Laws`
- **Source:** `packages/lakeport-json/src/LakeportJson/Laws.lean:757`

```lean
def LakeportJson.verifiedSampleJson : LakeportJson.Json
```

Representative complex JSON AST exercising nested objects, arrays, escapes, decimals, and emoji.

### `LakeportJson.verifiedRawComplexInput` (def)

- **Module:** `LakeportJson.Laws`
- **Source:** `packages/lakeport-json/src/LakeportJson/Laws.lean:765`

```lean
def LakeportJson.verifiedRawComplexInput : String
```

Raw JSON with explicit `\uD83D\uDE80` surrogate pair (sliced mid-escape across 5-byte chunks!) and `-7`.

### `LakeportJson.lexStep` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:24`

```lean
def LakeportJson.lexStep : LakeportJson.LexState → UInt8 → LakeportJson.LexState
```

Single-byte deterministic transition of the JSON string/escape automaton.

### `LakeportJson.lexStepList` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:36`

```lean
def LakeportJson.lexStepList : LakeportJson.LexState → List UInt8 → LakeportJson.LexState
```

Sequential multi-byte transition over a `List UInt8`.

### `LakeportJson.lexSummarizeList` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:81`

```lean
def LakeportJson.lexSummarizeList : List UInt8 → LakeportJson.LexTrans
```

Reference list homomorphism into `LexTrans` for formal verification.

### `LakeportJson.lexSummarizeChunks` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:86`

```lean
def LakeportJson.lexSummarizeChunks : List (List UInt8) → LakeportJson.LexTrans
```

Fold chunk summaries left-to-right over a list of byte chunks.

### `LakeportJson.lexSummarizeSliceLoop` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:149`

```lean
def LakeportJson.lexSummarizeSliceLoop : ByteArray → Nat → Nat → Nat → LakeportJson.LexTrans → LakeportJson.LexTrans
```

### `LakeportJson.lexSummarizeSliceFast` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:161`

```lean
def LakeportJson.lexSummarizeSliceFast : ByteArray → Nat → Nat → LakeportJson.LexTrans
```

### `LakeportJson.lexSummarizeSlice` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:174`

```lean
def LakeportJson.lexSummarizeSlice : ByteArray → Nat → Nat → LakeportJson.LexTrans
```

SWAR-accelerated `LexTrans` summarizer over `bs[start .. stop)`.
Processes 8 bytes in a single step whenever no `"` (`0x22`) or `\` (`0x5C`) occurs in the 64-bit word!

### `LakeportJson.stackSummarizeList` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:217`

```lean
def LakeportJson.stackSummarizeList : List UInt8 → LakeportJson.StackSummary
```

Reference list homomorphism of unquoted bytes into `StackSummary`.

### `LakeportJson.stackSummarizeChunks` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:222`

```lean
def LakeportJson.stackSummarizeChunks : List (List UInt8) → LakeportJson.StackSummary
```

Fold `StackSummary` across a list of byte chunks.

### `LakeportJson.spawnLexTasksLoop` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:235`

```lean
def LakeportJson.spawnLexTasksLoop : ByteArray →
  Nat →
    Nat →
      Nat →
        Nat →
          Nat →
            Array (Nat × Nat × Task LakeportJson.LexTrans) →
              Array (Nat × Nat × Task LakeportJson.LexTrans)
```

### `LakeportJson.collectLexSpansLoop` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:248`

```lean
def LakeportJson.collectLexSpansLoop : Array (Nat × Nat × Task LakeportJson.LexTrans) →
  Nat →
    Nat →
      LakeportJson.LexState →
        Array LakeportJson.ChunkSpan → Array LakeportJson.ChunkSpan × LakeportJson.LexState
```

### `LakeportJson.resolveChunksParallel` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:261`

```lean
def LakeportJson.resolveChunksParallel : ByteArray → Nat → Array LakeportJson.ChunkSpan × LakeportJson.LexState
```

Pass 1 of the two-pass parallel structural scanner:
Splits `bs` into chunks of `max 1 chunkSize` bytes, computes `LexTrans` per chunk concurrently
via `Task.spawn`, and resolves exact `entryState` for every chunk via monoid prefix evaluation.
Returns `(spans, finalState)`.

### `LakeportJson.parallelThresholdBytes` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:22`

```lean
def LakeportJson.parallelThresholdBytes : Nat
```

Byte-size threshold at or above which `JsonTape.index` auto-dispatches to parallel `Task.spawn`.

### `LakeportJson.byteAt` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:60`

```lean
def LakeportJson.byteAt : ByteArray → Nat → UInt8
```

Total, panic-free byte lookup on `ByteArray` (returns `0` when out of bounds).

### `LakeportJson.maxScientificExponent` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:211`

```lean
def LakeportJson.maxScientificExponent : Nat
```

Maximum magnitude of explicit scientific `e`/`E` exponent to prevent memory DoS.

### `LakeportJson.isDigitByte` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:214`

```lean
def LakeportJson.isDigitByte : UInt8 → Bool
```

### `LakeportJson.parseDigitsPrefix` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:217`

```lean
def LakeportJson.parseDigitsPrefix : List UInt8 → Nat → Nat × List UInt8
```

Parse remaining integer digits from a byte list, returning `(acc, rest)`.

### `LakeportJson.parseFracDigitsPrefix` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:226`

```lean
def LakeportJson.parseFracDigitsPrefix : List UInt8 → Nat → Nat → Nat × Nat × List UInt8
```

Count & accumulate fractional digits, returning `(acc, fracCount, rest)`.

### `LakeportJson.finalizeNumber` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:235`

```lean
def LakeportJson.finalizeNumber : Bool → Nat → Nat → Bool → Bool → Nat → Except LakeportJson.JsonErrorKind LakeportJson.JsonNumber
```

Apply optional scientific notation shift `sciSign * sciMag` to `(neg, mag, fracLen)`.

### `LakeportJson.parseJsonNumberByteList` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:255`

```lean
def LakeportJson.parseJsonNumberByteList : List UInt8 → Except LakeportJson.JsonErrorKind LakeportJson.JsonNumber
```

Reference & standalone RFC 8259 number parser on a byte list (exact full-token match).

### `LakeportJson.scanIntDigitsLoop` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:311`

```lean
def LakeportJson.scanIntDigitsLoop : ByteArray → Nat → Nat → Nat → Nat → Nat × Nat
```

### `LakeportJson.scanFracDigitsLoop` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:320`

```lean
def LakeportJson.scanFracDigitsLoop : ByteArray → Nat → Nat → Nat → Nat → Nat → Nat × Nat × Nat
```

### `LakeportJson.scanExpDigitsLoop` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:330`

```lean
def LakeportJson.scanExpDigitsLoop : ByteArray → Nat → Nat → Nat → Nat → Nat × Nat
```

### `LakeportJson.scanJsonNumberBytes` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:341`

```lean
def LakeportJson.scanJsonNumberBytes : ByteArray → Nat → Nat → Except (Nat × LakeportJson.JsonErrorKind) (LakeportJson.JsonNumber × Nat)
```

In-place zero-allocation RFC 8259 number scanner on `bs : ByteArray` starting at `start` up to `stop`.
Stops at the end of the number token and returns `(JsonNumber, nextPos)`.

### `LakeportJson.parseJsonNumberBytes` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:406`

```lean
def LakeportJson.parseJsonNumberBytes : (bs : ByteArray) →
  optParam Nat 0 → optParam Nat bs.size → Except LakeportJson.JsonError LakeportJson.JsonNumber
```

Parse an exact `ByteArray` slice `[start, stop)` as a JSON number.

### `LakeportJson.parseJsonNumber` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:415`

```lean
def LakeportJson.parseJsonNumber : String → Except LakeportJson.JsonError LakeportJson.JsonNumber
```

Parse a standalone string `s` as an RFC 8259 `JsonNumber`.

<details>
<summary>Proofs / Theorems in `LakeportJson` (20)</summary>

- **`LakeportJson.lexSummarizeList_append`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:57`)
  ```lean
  theorem LakeportJson.lexSummarizeList_append : ∀ (xs ys : List UInt8), LakeportJson.lexSummarizeList (xs ++ ys) = (LakeportJson.lexSummarizeList xs).comp (LakeportJson.lexSummarizeList ys)
  ```
  `lexSummarizeList` is a monoid homomorphism from `(List UInt8, ++, [])` to `(LexTrans, comp, id)`.
- **`LakeportJson.lexSummarizeList_eval`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:65`)
  ```lean
  theorem LakeportJson.lexSummarizeList_eval : ∀ (xs : List UInt8) (s0 : LakeportJson.LexState), (LakeportJson.lexSummarizeList xs).eval s0 = LakeportJson.lexStepList s0 xs
  ```
  Evaluating the transition summary of `xs` on any `s0` equals sequential byte-by-byte stepping.
- **`LakeportJson.lexSummarizeChunks_foldl_eq`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:73`)
  ```lean
  theorem LakeportJson.lexSummarizeChunks_foldl_eq : ∀ (chunks : List (List UInt8)) (acc : LakeportJson.LexTrans), List.foldl (fun a c ↦ a.comp (LakeportJson.lexSummarizeList c)) acc chunks = acc.comp (LakeportJson.lexSummarizeList chunks.flatten)
  ```
- **`LakeportJson.lexSummarizeChunks_eq_flatten`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:82`)
  ```lean
  theorem LakeportJson.lexSummarizeChunks_eq_flatten : ∀ (chunks : List (List UInt8)), LakeportJson.lexSummarizeChunks chunks = LakeportJson.lexSummarizeList chunks.flatten
  ```
  **Parallel Lexical Chunk Equivalence Theorem**: Summarizing any arbitrary chunking `chunks : List (List UInt8)` independently and folding via `LexTrans.comp` yields the exact same transition table as summarizing `chunks.flatten` sequentially!
- **`LakeportJson.lexSummarizeChunks_eval`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:92`)
  ```lean
  theorem LakeportJson.lexSummarizeChunks_eval : ∀ (chunks : List (List UInt8)) (s0 : LakeportJson.LexState), (LakeportJson.lexSummarizeChunks chunks).eval s0 = LakeportJson.lexStepList s0 chunks.flatten
  ```
  Evaluating parallel chunk summaries on any initial state `s0` matches `lexStepList s0 chunks.flatten`.
- **`LakeportJson.stackSummarizeList_append`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:133`)
  ```lean
  theorem LakeportJson.stackSummarizeList_append : ∀ (xs ys : List UInt8), LakeportJson.stackSummarizeList (xs ++ ys) = (LakeportJson.stackSummarizeList xs).combine (LakeportJson.stackSummarizeList ys)
  ```
  `stackSummarizeList` is a monoid homomorphism from `(List UInt8, ++, [])` to `(StackSummary, combine, empty)`.
- **`LakeportJson.stackSummarizeChunks_foldl_eq`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:141`)
  ```lean
  theorem LakeportJson.stackSummarizeChunks_foldl_eq : ∀ (chunks : List (List UInt8)) (acc : LakeportJson.StackSummary), List.foldl (fun a c ↦ a.combine (LakeportJson.stackSummarizeList c)) acc chunks = acc.combine (LakeportJson.stackSummarizeList chunks.flatten)
  ```
- **`LakeportJson.stackSummarizeChunks_eq_flatten`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:150`)
  ```lean
  theorem LakeportJson.stackSummarizeChunks_eq_flatten : ∀ (chunks : List (List UInt8)), LakeportJson.stackSummarizeChunks chunks = LakeportJson.stackSummarizeList chunks.flatten
  ```
  Parallel folding of `StackSummary` across chunks equals sequential summarization of `chunks.flatten`.
- **`LakeportJson.decodeOptionPayload_encodeOptionPayload`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:207`)
  ```lean
  theorem LakeportJson.decodeOptionPayload_encodeOptionPayload : ∀ (j : LakeportJson.Json), LakeportJson.decodeOptionPayload (LakeportJson.encodeOptionPayload j) = some j
  ```
- **`LakeportJson.decodeJsonList_map_toJson`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:236`)
  ```lean
  theorem LakeportJson.decodeJsonList_map_toJson : ∀ {α : Type u} [inst : LakeportJson.ToJson α] [inst_1 : LakeportJson.FromJson α] [LakeportJson.LawfulJsonCodec α] (xs : List α), LakeportJson.decodeJsonList (List.map LakeportJson.ToJson.toJson xs) = Except.ok xs
  ```
- **`LakeportJson.parseJsonNumber_toString`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:581`)
  ```lean
  theorem LakeportJson.parseJsonNumber_toString : ∀ (n : LakeportJson.JsonNumber), LakeportJson.parseJsonNumber n.toString = Except.ok n
  ```
  **Universal `JsonNumber` Serializer/Parser Round-Trip Theorem**: Every lossless `JsonNumber` (`mantissa : Int`, `exponent : Nat`) formats via `JsonNumber.toString` to a strict RFC 8259 decimal string that `parseJsonNumber` parses back to `.ok n` identically.
- **`LakeportJson.roundtrip_verifiedSampleJson`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:774`)
  ```lean
  theorem LakeportJson.roundtrip_verifiedSampleJson : LakeportJson.Json.parse LakeportJson.verifiedSampleJson.stringify = Except.ok LakeportJson.verifiedSampleJson
  ```
  Kernel-verified `Json.parse (Json.stringify x) = .ok x` on nested objects, escapes, decimals & emoji.
- **`LakeportJson.surrogate_pair_rocket_verified`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:779`)
  ```lean
  theorem LakeportJson.surrogate_pair_rocket_verified : LakeportJson.Json.parse "\"\\uD83D\\uDE80\"" = Except.ok (LakeportJson.Json.str "🚀")
  ```
  Kernel-verified UTF-16 surrogate pair decoding (`\uD83D\uDE80` -> U+1F680 `"🚀"`).
- **`LakeportJson.parallel_5byte_eq_sequential`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:784`)
  ```lean
  theorem LakeportJson.parallel_5byte_eq_sequential : LakeportJson.Json.parseParallel 5 LakeportJson.verifiedRawComplexInput.toUTF8 = LakeportJson.Json.parse LakeportJson.verifiedRawComplexInput
  ```
  **Kernel-Verified 5-Byte Parallel vs Sequential Parser Parity**: Cutting `verifiedRawComplexInput` into tiny 5-byte parallel `Task.spawn` chunks (slicing right through the middle of `\uD83D\uDE80`, `-7`, and brackets) produces the exact same `Json` AST as `Json.parse`!
- **`LakeportJson.reject_lone_high_surrogate`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:793`)
  ```lean
  theorem LakeportJson.reject_lone_high_surrogate : (LakeportJson.Json.parse "\"\\uD83D\"").isOk = false
  ```
  Kernel-verified rejection of an unpaired UTF-16 high surrogate `\uD83D`.
- **`LakeportJson.reject_lone_low_surrogate`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:798`)
  ```lean
  theorem LakeportJson.reject_lone_low_surrogate : (LakeportJson.Json.parse "\"\\uDE80\"").isOk = false
  ```
  Kernel-verified rejection of an unpaired UTF-16 low surrogate `\uDE80`.
- **`LakeportJson.reject_unescaped_control_char`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:803`)
  ```lean
  theorem LakeportJson.reject_unescaped_control_char : (LakeportJson.Json.parse "\"a\x01b\"").isOk = false
  ```
  Kernel-verified rejection of unescaped ASCII control character (`0x01`) inside a string.
- **`LakeportJson.reject_trailing_comma`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:808`)
  ```lean
  theorem LakeportJson.reject_trailing_comma : (LakeportJson.Json.parse "[1,]").isOk = false
  ```
  Kernel-verified rejection of trailing comma in array.
- **`LakeportJson.reject_leading_zero`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:813`)
  ```lean
  theorem LakeportJson.reject_leading_zero : (LakeportJson.Json.parse "01").isOk = false
  ```
  Kernel-verified rejection of leading zero in integer (`01`).
- **`LakeportJson.reject_trailing_bytes`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:818`)
  ```lean
  theorem LakeportJson.reject_trailing_bytes : (LakeportJson.Json.parse "[1] x").isOk = false
  ```
  Kernel-verified rejection of trailing non-whitespace tokens after top-level JSON value.

</details>

## Namespace `LakeportJson.Json`

### `LakeportJson.Json.fieldAs` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:282`

```lean
def LakeportJson.Json.fieldAs : LakeportJson.Json →
  (α : Type) → [LakeportJson.FromJson α] → String → Except LakeportJson.JsonError α
```

Look up required field `k` on `j` and decode it as `α`.

### `LakeportJson.Json.getObjValAs?` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:287`

```lean
def LakeportJson.Json.getObjValAs? : LakeportJson.Json →
  (α : Type) → [LakeportJson.FromJson α] → String → Except LakeportJson.JsonError α
```

Alias of `Json.fieldAs` matching `Lean.Json.getObjValAs?` ergonomics.

### `LakeportJson.Json.fieldOpt` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:291`

```lean
def LakeportJson.Json.fieldOpt : LakeportJson.Json →
  (α : Type) → [LakeportJson.FromJson α] → String → Except LakeportJson.JsonError (Option α)
```

Look up optional field `k` on object `j`: returns `.ok none` if `k` is absent OR `.null`,
and decodes non-null values as `α`. Fails if `j` is not a JSON object or if `k` has the wrong type.

### `LakeportJson.Json.fieldD` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:309`

```lean
def LakeportJson.Json.fieldD : LakeportJson.Json →
  (α : Type) → [LakeportJson.FromJson α] → String → α → Except LakeportJson.JsonError α
```

Look up optional field `k` on object `j` with fallback `default : α` when `k` is absent or `.null`.

### `LakeportJson.Json.atAs` (def)

- **Module:** `LakeportJson.Codec`
- **Source:** `packages/lakeport-json/src/LakeportJson/Codec.lean:317`

```lean
def LakeportJson.Json.atAs : LakeportJson.Json → (α : Type) → [LakeportJson.FromJson α] → Nat → Except LakeportJson.JsonError α
```

Look up index `i` in JSON array `j` and decode it as `α`.

### `LakeportJson.Json.parseBytes` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:1003`

```lean
def LakeportJson.Json.parseBytes : ByteArray → Except LakeportJson.JsonError LakeportJson.Json
```

Parse strict RFC 8259 UTF-8 `ByteArray` into `Json` (SWAR + KeyCache fast path).

### `LakeportJson.Json.parse` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:1007`

```lean
def LakeportJson.Json.parse : String → Except LakeportJson.JsonError LakeportJson.Json
```

Parse strict RFC 8259 `String` into `Json` (zero-copy `String` SWAR + KeyCache fast path).

### `LakeportJson.Json.toUTF8` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:437`

```lean
def LakeportJson.Json.toUTF8 : LakeportJson.Json → ByteArray
```

Serialize `j` to compact UTF-8 `ByteArray`.

### `LakeportJson.Json.stringify` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:441`

```lean
def LakeportJson.Json.stringify : LakeportJson.Json → String
```

Serialize `j` to compact RFC 8259 JSON `String`.

### `LakeportJson.Json.compress` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:445`

```lean
def LakeportJson.Json.compress : LakeportJson.Json → String
```

Alias of `Json.stringify` (`Lean.Json.compress` compatibility).

### `LakeportJson.Json.render` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:449`

```lean
def LakeportJson.Json.render : LakeportJson.Json → String
```

Alias of `Json.stringify`.

### `LakeportJson.Json.pretty` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:453`

```lean
def LakeportJson.Json.pretty : LakeportJson.Json → optParam Nat 2 → String
```

Pretty-print `j` with configurable `indent` spaces per level (default `2`).

### `LakeportJson.Json.parseLinesParallel` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:370`

```lean
def LakeportJson.Json.parseLinesParallel : ByteArray → optParam Nat 16384 → Except LakeportJson.JsonError (Array LakeportJson.Json)
```

Parse newline-delimited JSON (`NDJSON` / `JSONL`) in parallel across CPU cores via `Task.spawn`.
Blank/whitespace-only lines are skipped; malformed lines report exact document-global `(offset, line, col)`.

### `LakeportJson.Json.parseParallel` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1697`

```lean
def LakeportJson.Json.parseParallel : optParam Nat LakeportJson.parallelThresholdBytes →
  ByteArray → Except LakeportJson.JsonError LakeportJson.Json
```

Parse `b` into `Json` using the 2-pass parallel `Task.spawn` monoid + SWAR tape indexer
with configurable `chunkSize` (defaults to `65536` bytes; supports arbitrary sizes down to `1` byte).

### `LakeportJson.Json.parseAuto` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1705`

```lean
def LakeportJson.Json.parseAuto : ByteArray → Except LakeportJson.JsonError LakeportJson.Json
```

Auto-dispatching `ByteArray` DOM parser: uses single-pass SWAR + `KeyCache` `Json.parseBytes`
for full `Json` AST materialization (use `JsonTape.index` for parallel zero-copy `JsonCursor` indexing).

### `LakeportJson.Json.decEq` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:434`

```lean
def LakeportJson.Json.decEq : (a b : LakeportJson.Json) → Decidable (a = b)
```

### `LakeportJson.Json.decEqList` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:464`

```lean
def LakeportJson.Json.decEqList : (a b : List LakeportJson.Json) → Decidable (a = b)
```

### `LakeportJson.Json.decEqFields` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:473`

```lean
def LakeportJson.Json.decEqFields : (a b : List (String × LakeportJson.Json)) → Decidable (a = b)
```

### `LakeportJson.Json.mkObj` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:503`

```lean
def LakeportJson.Json.mkObj : List (String × LakeportJson.Json) → LakeportJson.Json
```

Construct a JSON object from a list of `(key, value)` pairs.

### `LakeportJson.Json.nat` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:507`

```lean
def LakeportJson.Json.nat : Nat → LakeportJson.Json
```

Construct a JSON integer from `Nat`.

### `LakeportJson.Json.int` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:511`

```lean
def LakeportJson.Json.int : Int → LakeportJson.Json
```

Construct a JSON integer from `Int`.

### `LakeportJson.Json.kindName` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:515`

```lean
def LakeportJson.Json.kindName : LakeportJson.Json → String
```

Human-readable JSON type name for diagnostics.

### `LakeportJson.Json.isNull` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:524`

```lean
def LakeportJson.Json.isNull : LakeportJson.Json → Bool
```

True iff the JSON value is `.null`.

### `LakeportJson.Json.asBool?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:529`

```lean
def LakeportJson.Json.asBool? : LakeportJson.Json → Option Bool
```

Extract `Bool` if the value is `.bool`, otherwise `none`.

### `LakeportJson.Json.asString?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:534`

```lean
def LakeportJson.Json.asString? : LakeportJson.Json → Option String
```

Extract `String` if the value is `.str`, otherwise `none`.

### `LakeportJson.Json.asNum?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:539`

```lean
def LakeportJson.Json.asNum? : LakeportJson.Json → Option LakeportJson.JsonNumber
```

Extract `JsonNumber` if the value is `.num`, otherwise `none`.

### `LakeportJson.Json.asInt?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:544`

```lean
def LakeportJson.Json.asInt? : LakeportJson.Json → Option Int
```

Extract exact `Int` if the value is an integral `.num`, otherwise `none`.

### `LakeportJson.Json.asNat?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:549`

```lean
def LakeportJson.Json.asNat? : LakeportJson.Json → Option Nat
```

Extract exact `Nat` if the value is a non-negative integral `.num`, otherwise `none`.

### `LakeportJson.Json.asArr?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:554`

```lean
def LakeportJson.Json.asArr? : LakeportJson.Json → Option (Array LakeportJson.Json)
```

Extract `Array Json` if the value is `.arr`, otherwise `none`.

### `LakeportJson.Json.asObj?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:559`

```lean
def LakeportJson.Json.asObj? : LakeportJson.Json → Option (Array (String × LakeportJson.Json))
```

Extract object field array `Array (String × Json)` if the value is `.obj`, otherwise `none`.

### `LakeportJson.Json.field?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:564`

```lean
def LakeportJson.Json.field? : LakeportJson.Json → String → Option LakeportJson.Json
```

Look up field `k` in a JSON object, returning `none` if not an object or missing.

### `LakeportJson.Json.field` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:575`

```lean
def LakeportJson.Json.field : LakeportJson.Json → String → Except LakeportJson.JsonError LakeportJson.Json
```

Look up required field `k` in a JSON object.

### `LakeportJson.Json.getObjVal?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:587`

```lean
def LakeportJson.Json.getObjVal? : LakeportJson.Json → String → Except LakeportJson.JsonError LakeportJson.Json
```

Alias of `Json.field` matching `Lean.Json.getObjVal?` ergonomics.

### `LakeportJson.Json.at?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:591`

```lean
def LakeportJson.Json.at? : LakeportJson.Json → Nat → Option LakeportJson.Json
```

Look up index `i` in a JSON array, returning `none` if out of bounds or not an array.

### `LakeportJson.Json.atIdx` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:598`

```lean
def LakeportJson.Json.atIdx : LakeportJson.Json → Nat → Except LakeportJson.JsonError LakeportJson.Json
```

Look up index `i` in a JSON array with structured `JsonError` on failure.

## Namespace `LakeportJson.JsonChunkParser`

### `LakeportJson.JsonChunkParser.init` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:257`

```lean
def LakeportJson.JsonChunkParser.init : ByteArray → LakeportJson.JsonChunkParser
```

Initialize a cooperative parser over `input`.

### `LakeportJson.JsonChunkParser.isDone` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:261`

```lean
def LakeportJson.JsonChunkParser.isDone : LakeportJson.JsonChunkParser → Bool
```

True when all input bytes have been consumed and `finish` has completed.

### `LakeportJson.JsonChunkParser.step` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:265`

```lean
def LakeportJson.JsonChunkParser.step : LakeportJson.JsonChunkParser →
  optParam Nat 16384 →
    Except LakeportJson.JsonError (LakeportJson.JsonChunkParser × Array LakeportJson.Json × Bool)
```

Advance parsing by at most `maxBytes` bytes (minimum 1 byte), returning
`(nextParser, emittedFrames, isDone)`.

## Namespace `LakeportJson.JsonCursor`

### `LakeportJson.JsonCursor.TapeMatCtx` (structure)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1462`

```lean
structure LakeportJson.JsonCursor.TapeMatCtx : Type → Type
```

**Fields:**

- `rIdx` : `{σ : Type} → LakeportJson.JsonCursor.TapeMatCtx σ → ST.Ref σ UInt32` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1463`)
- `kcMeta` : `{σ : Type} → LakeportJson.JsonCursor.TapeMatCtx σ → ST.Ref σ (Array UInt32)` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1464`)
- `kcStrs` : `{σ : Type} → LakeportJson.JsonCursor.TapeMatCtx σ → ST.Ref σ (Array String)` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1465`)

### `LakeportJson.JsonCursor.MatFrame` (inductive)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1347`

```lean
inductive LakeportJson.JsonCursor.MatFrame : Type
```

**Constructors:**

- `arr` : `Array LakeportJson.Json → LakeportJson.JsonCursor.MatFrame` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1348`)
- `obj` : `Array (String × LakeportJson.Json) → Option String → LakeportJson.JsonCursor.MatFrame` (`packages/lakeport-json/src/LakeportJson/Tape.lean:1349`)

### `LakeportJson.JsonCursor.nodeCount` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1222`

```lean
def LakeportJson.JsonCursor.nodeCount : Array UInt32 → Nat
```

Number of logical nodes stored in `nodes : Array UInt32`.

### `LakeportJson.JsonCursor.nextValueIdx` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1226`

```lean
def LakeportJson.JsonCursor.nextValueIdx : Array UInt32 → Nat → Nat
```

Advance past the value at logical index `pos` in `O(1)` time by jumping via container `closeIdx` headers.

### `LakeportJson.JsonCursor.isNull` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1235`

```lean
def LakeportJson.JsonCursor.isNull : LakeportJson.JsonCursor → Bool
```

True if the cursor points at JSON `null`.

### `LakeportJson.JsonCursor.asBool?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1242`

```lean
def LakeportJson.JsonCursor.asBool? : LakeportJson.JsonCursor → Option Bool
```

Extract `Bool` if the cursor points at `true` or `false`.

### `LakeportJson.JsonCursor.asString?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1252`

```lean
def LakeportJson.JsonCursor.asString? : LakeportJson.JsonCursor → Option String
```

Materialize `String` on demand if the cursor points at a JSON string.

### `LakeportJson.JsonCursor.asNum?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1259`

```lean
def LakeportJson.JsonCursor.asNum? : LakeportJson.JsonCursor → Option LakeportJson.JsonNumber
```

Materialize `JsonNumber` on demand if the cursor points at a JSON number.

### `LakeportJson.JsonCursor.asInt?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1275`

```lean
def LakeportJson.JsonCursor.asInt? : LakeportJson.JsonCursor → Option Int
```

Materialize `Int` on demand if the cursor points at an integral JSON number.

### `LakeportJson.JsonCursor.asNat?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1281`

```lean
def LakeportJson.JsonCursor.asNat? : LakeportJson.JsonCursor → Option Nat
```

Materialize `Nat` on demand if the cursor points at a non-negative integral JSON number.

### `LakeportJson.JsonCursor.findFieldLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1287`

```lean
def LakeportJson.JsonCursor.findFieldLoop : LakeportJson.JsonTape → String → ByteArray → Nat → Nat → Option LakeportJson.JsonCursor
```

### `LakeportJson.JsonCursor.field?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1303`

```lean
def LakeportJson.JsonCursor.field? : LakeportJson.JsonCursor → String → Option LakeportJson.JsonCursor
```

Navigate to field `k` of a JSON object in zero-copy fashion, skipping non-matching nested
objects/arrays in `O(1)` per field via tape jump indices.

### `LakeportJson.JsonCursor.hopArrayLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1319`

```lean
def LakeportJson.JsonCursor.hopArrayLoop : Array UInt32 → Nat → Nat → Option Nat
```

### `LakeportJson.JsonCursor.at?` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1326`

```lean
def LakeportJson.JsonCursor.at? : LakeportJson.JsonCursor → Nat → Option LakeportJson.JsonCursor
```

Navigate to element `i` of a JSON array in zero-copy fashion, checking bounds in `O(1)`
and hopping over preceding nested elements in `O(1)` per sibling.

### `LakeportJson.JsonCursor.decodeScalarNode` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1352`

```lean
def LakeportJson.JsonCursor.decodeScalarNode : ByteArray → UInt32 → UInt32 → LakeportJson.Json
```

### `LakeportJson.JsonCursor.pushToMatStack` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1366`

```lean
def LakeportJson.JsonCursor.pushToMatStack : Array LakeportJson.JsonCursor.MatFrame → LakeportJson.Json → Array LakeportJson.JsonCursor.MatFrame
```

### `LakeportJson.JsonCursor.toJsonLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1374`

```lean
def LakeportJson.JsonCursor.toJsonLoop : ByteArray →
  Array UInt32 → Nat → Nat → Nat → Array LakeportJson.JsonCursor.MatFrame → LakeportJson.Json
```

### `LakeportJson.JsonCursor.toJsonSpec` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1434`

```lean
def LakeportJson.JsonCursor.toJsonSpec : LakeportJson.JsonCursor → LakeportJson.Json
```

Pure `Nat` kernel-reducible specification of `JsonCursor.toJson`.

### `LakeportJson.JsonCursor.decodeTapeCleanStrFast` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1453`

```lean
def LakeportJson.JsonCursor.decodeTapeCleanStrFast : (s : String) → (lim : USize) → lim.toNat ≤ s.utf8ByteSize → UInt32 → UInt32 → String
```

### `LakeportJson.JsonCursor.decodeTapeKeyST` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1467`

```lean
def LakeportJson.JsonCursor.decodeTapeKeyST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      lim.toNat ≤ s.utf8ByteSize →
        ByteArray → UInt32 → UInt32 → LakeportJson.JsonCursor.TapeMatCtx σ → ST σ String
```

### `LakeportJson.JsonCursor.decodeScalarNodeFast` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1515`

```lean
def LakeportJson.JsonCursor.decodeScalarNodeFast : (s : String) →
  (lim : USize) → lim.toNat ≤ s.utf8ByteSize → ByteArray → UInt32 → UInt32 → LakeportJson.Json
```

### `LakeportJson.JsonCursor.toJsonValST` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1549`

```lean
def LakeportJson.JsonCursor.toJsonValST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      lim.toNat ≤ s.utf8ByteSize →
        ByteArray →
          (nodes : Array UInt32) →
            (nLen : USize) →
              nLen.toNat ≤ nodes.size →
                Nat → LakeportJson.JsonCursor.TapeMatCtx σ → ST σ LakeportJson.Json
```

### `LakeportJson.JsonCursor.toJsonArrST` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1603`

```lean
def LakeportJson.JsonCursor.toJsonArrST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      lim.toNat ≤ s.utf8ByteSize →
        ByteArray →
          (nodes : Array UInt32) →
            (nLen : USize) →
              nLen.toNat ≤ nodes.size →
                Nat →
                  USize →
                    Array LakeportJson.Json →
                      LakeportJson.JsonCursor.TapeMatCtx σ → ST σ (Array LakeportJson.Json)
```

### `LakeportJson.JsonCursor.toJsonObjST` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1619`

```lean
def LakeportJson.JsonCursor.toJsonObjST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      lim.toNat ≤ s.utf8ByteSize →
        ByteArray →
          (nodes : Array UInt32) →
            (nLen : USize) →
              nLen.toNat ≤ nodes.size →
                Nat →
                  USize →
                    Array (String × LakeportJson.Json) →
                      LakeportJson.JsonCursor.TapeMatCtx σ →
                        ST σ (Array (String × LakeportJson.Json))
```

### `LakeportJson.JsonCursor.toJsonFast` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1654`

```lean
def LakeportJson.JsonCursor.toJsonFast : LakeportJson.JsonCursor → LakeportJson.Json
```

### `LakeportJson.JsonCursor.toJson` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1685`

```lean
def LakeportJson.JsonCursor.toJson : LakeportJson.JsonCursor → LakeportJson.Json
```

Materialize the `Json` AST subtree rooted at `c` using an explicit heap stack (`O(1)` C stack),
exact pre-sized `Array.mkEmpty` allocations from tape container counts, `KeyCache`, and single-UTF8-pass `fastExtractClean`.

## Namespace `LakeportJson.JsonCursor.decodeScalarNodeFast`

<details>
<summary>Proofs / Theorems in `LakeportJson.JsonCursor.decodeScalarNodeFast` (1)</summary>

- **`LakeportJson.JsonCursor.decodeScalarNodeFast.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem LakeportJson.JsonCursor.decodeScalarNodeFast.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (hLim : lim.toNat ≤ s.utf8ByteSize) (source source_1 : ByteArray), source = source_1 → ∀ (w0 w0_1 : UInt32), w0 = w0_1 → ∀ (w1 w1_1 : UInt32), w1 = w1_1 → LakeportJson.JsonCursor.decodeScalarNodeFast s lim hLim source w0 w1 = LakeportJson.JsonCursor.decodeScalarNodeFast s_1 lim_1 ⋯ source_1 w0_1 w1_1
  ```

</details>

## Namespace `LakeportJson.JsonCursor.decodeTapeKeyST`

<details>
<summary>Proofs / Theorems in `LakeportJson.JsonCursor.decodeTapeKeyST` (1)</summary>

- **`LakeportJson.JsonCursor.decodeTapeKeyST.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem LakeportJson.JsonCursor.decodeTapeKeyST.congr_simp : ∀ {σ : Type} (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (hLim : lim.toNat ≤ s.utf8ByteSize) (source source_1 : ByteArray), source = source_1 → ∀ (w0 w0_1 : UInt32), w0 = w0_1 → ∀ (w1 w1_1 : UInt32), w1 = w1_1 → ∀ (ctx ctx_1 : LakeportJson.JsonCursor.TapeMatCtx σ), ctx = ctx_1 → ∀ (a a_1 : Void σ), a = a_1 → LakeportJson.JsonCursor.decodeTapeKeyST s lim hLim source w0 w1 ctx a = LakeportJson.JsonCursor.decodeTapeKeyST s_1 lim_1 ⋯ source_1 w0_1 w1_1 ctx_1 a_1
  ```

</details>

## Namespace `LakeportJson.JsonError`

### `LakeportJson.JsonError.computeLineColLoop` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:66`

```lean
def LakeportJson.JsonError.computeLineColLoop : ByteArray → Nat → Nat → Nat → Nat → Nat → Nat × Nat
```

### `LakeportJson.JsonError.computeLineCol` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:78`

```lean
def LakeportJson.JsonError.computeLineCol : ByteArray → Nat → Nat × Nat
```

Compute 1-based `(line, col)` for `offset` inside `bs` lazily on error paths.

### `LakeportJson.JsonError.atOffset` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:83`

```lean
def LakeportJson.JsonError.atOffset : ByteArray →
  Nat →
    (kind : LakeportJson.JsonErrorKind) → optParam String (toString kind) → LakeportJson.JsonError
```

Construct a `JsonError` at an exact byte `offset` in `bs`.

### `LakeportJson.JsonError.mkCodec` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:88`

```lean
def LakeportJson.JsonError.mkCodec : (kind : LakeportJson.JsonErrorKind) → optParam String (toString kind) → LakeportJson.JsonError
```

Construct a codec/accessor error not tied to a raw byte buffer.

## Namespace `LakeportJson.JsonNumber`

### `LakeportJson.JsonNumber.zero` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:105`

```lean
def LakeportJson.JsonNumber.zero : LakeportJson.JsonNumber
```

Zero JSON number (`0`).

### `LakeportJson.JsonNumber.fromNat` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:108`

```lean
def LakeportJson.JsonNumber.fromNat : Nat → LakeportJson.JsonNumber
```

Construct an integer `JsonNumber` from a `Nat` (`exponent = 0`).

### `LakeportJson.JsonNumber.fromInt` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:112`

```lean
def LakeportJson.JsonNumber.fromInt : Int → LakeportJson.JsonNumber
```

Construct an integer `JsonNumber` from an `Int` (`exponent = 0`).

### `LakeportJson.JsonNumber.normalizeAux` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:116`

```lean
def LakeportJson.JsonNumber.normalizeAux : Int → Nat → LakeportJson.JsonNumber
```

Strip redundant trailing decimal zeros (`{150, 1} -> {15, 0}`, `{0, k} -> {0, 0}`).

### `LakeportJson.JsonNumber.normalize` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:127`

```lean
def LakeportJson.JsonNumber.normalize : LakeportJson.JsonNumber → LakeportJson.JsonNumber
```

Normalize `n` by removing trailing fractional zeros (`1.50` → `1.5`, `0.00` → `0`).

### `LakeportJson.JsonNumber.equiv` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:131`

```lean
def LakeportJson.JsonNumber.equiv : LakeportJson.JsonNumber → LakeportJson.JsonNumber → Bool
```

Semantic numerical equivalence (`1.50 == 1.5`, `-0.0 == 0`).

### `LakeportJson.JsonNumber.toInt?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:135`

```lean
def LakeportJson.JsonNumber.toInt? : LakeportJson.JsonNumber → Option Int
```

Extract exact `Int` if `n` has no non-zero fractional digits.

### `LakeportJson.JsonNumber.toNat?` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:140`

```lean
def LakeportJson.JsonNumber.toNat? : LakeportJson.JsonNumber → Option Nat
```

Extract exact `Nat` if `n` is a non-negative integer.

### `LakeportJson.JsonNumber.natToDigitBytesAux` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:146`

```lean
def LakeportJson.JsonNumber.natToDigitBytesAux : Nat → Nat → List UInt8 → List UInt8
```

Convert `n : Nat` into non-empty ASCII digit bytes (`0x30 .. 0x39`), bounded by `fuel`.

### `LakeportJson.JsonNumber.natToDigitBytes` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:156`

```lean
def LakeportJson.JsonNumber.natToDigitBytes : Nat → List UInt8
```

### `LakeportJson.JsonNumber.natToDigitCharsAux` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:159`

```lean
def LakeportJson.JsonNumber.natToDigitCharsAux : Nat → Nat → List Char → List Char
```

Convert `n : Nat` into non-empty ASCII digit characters (`'0' .. '9'`).

### `LakeportJson.JsonNumber.natToDigitChars` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:169`

```lean
def LakeportJson.JsonNumber.natToDigitChars : Nat → List Char
```

### `LakeportJson.JsonNumber.toChars` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:172`

```lean
def LakeportJson.JsonNumber.toChars : LakeportJson.JsonNumber → List Char
```

Canonical RFC 8259 character list representation of `n`.

### `LakeportJson.JsonNumber.toString` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:186`

```lean
def LakeportJson.JsonNumber.toString : LakeportJson.JsonNumber → String
```

Canonical RFC 8259 decimal string representation of `n`.

### `LakeportJson.JsonNumber.toByteList` (def)

- **Module:** `LakeportJson.Types`
- **Source:** `packages/lakeport-json/src/LakeportJson/Types.lean:193`

```lean
def LakeportJson.JsonNumber.toByteList : LakeportJson.JsonNumber → List UInt8
```

Canonical RFC 8259 UTF-8 byte list of `n`.

## Namespace `LakeportJson.JsonStream`

### `LakeportJson.JsonStream.empty` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:46`

```lean
def LakeportJson.JsonStream.empty : LakeportJson.JsonStream
```

Fresh empty `JsonStream`.

### `LakeportJson.JsonStream.isIdle` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:56`

```lean
def LakeportJson.JsonStream.isIdle : LakeportJson.JsonStream → Bool
```

True if no partial frame is currently buffered.

### `LakeportJson.JsonStream.rebaseError` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:60`

```lean
def LakeportJson.JsonStream.rebaseError : Nat → LakeportJson.JsonError → LakeportJson.JsonError
```

Adjust a `JsonError` byte offset by adding `baseOffset` from previously consumed stream bytes.

### `LakeportJson.JsonStream.pushBytes` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:64`

```lean
def LakeportJson.JsonStream.pushBytes : LakeportJson.JsonStream →
  ByteArray → Except LakeportJson.JsonError (LakeportJson.JsonStream × Array LakeportJson.Json)
```

Feed an arbitrary `ByteArray` chunk into `s`, returning the updated `JsonStream` and all
complete `Json` frames decoded so far. Safe on 1-byte chunks splitting UTF-8 or `\uXXXX` escapes.

### `LakeportJson.JsonStream.push` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:207`

```lean
def LakeportJson.JsonStream.push : LakeportJson.JsonStream →
  String → Except LakeportJson.JsonError (LakeportJson.JsonStream × Array LakeportJson.Json)
```

Feed a UTF-8 `String` chunk into `s`.

### `LakeportJson.JsonStream.pushSseLine` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:211`

```lean
def LakeportJson.JsonStream.pushSseLine : LakeportJson.JsonStream →
  String → Except LakeportJson.JsonError (LakeportJson.JsonStream × Array LakeportJson.Json)
```

Feed a Server-Sent Events (`SSE`) line into `s`.
Lines starting with `"data:"` push their payload followed by `"\n"`; comment/metadata lines are ignored.

### `LakeportJson.JsonStream.finish` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:223`

```lean
def LakeportJson.JsonStream.finish : LakeportJson.JsonStream → Except LakeportJson.JsonError (Array LakeportJson.Json)
```

Signal end-of-stream (`EOF`), flushing any pending trailing scalar/frame and verifying
no unclosed string or container remains.

## Namespace `LakeportJson.JsonTape`

### `LakeportJson.JsonTape.indexParallel` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1135`

```lean
def LakeportJson.JsonTape.indexParallel : Nat →
  ByteArray →
    optParam Nat LakeportJson.Parser.defaultMaxDepth →
      Except LakeportJson.JsonError LakeportJson.JsonTape
```

Index `b` using the 2-pass parallel `Task.spawn` monoid + SWAR scanner with explicit `chunkSize`.
Works identically for any `chunkSize ≥ 1` (even 17-byte chunks slicing mid-escape or mid-surrogate!).

### `LakeportJson.JsonTape.indexSequentialSpec` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1154`

```lean
def LakeportJson.JsonTape.indexSequentialSpec : ByteArray →
  optParam Nat LakeportJson.Parser.defaultMaxDepth →
    optParam Bool false → Except LakeportJson.JsonError LakeportJson.JsonTape
```

Pure `Nat` kernel-reducible specification of single-thread structural indexing.

### `LakeportJson.JsonTape.indexSequentialFast` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1170`

```lean
def LakeportJson.JsonTape.indexSequentialFast : ByteArray →
  optParam Nat LakeportJson.Parser.defaultMaxDepth →
    optParam Bool false → Except LakeportJson.JsonError LakeportJson.JsonTape
```

### `LakeportJson.JsonTape.indexSequential` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1186`

```lean
def LakeportJson.JsonTape.indexSequential : ByteArray →
  optParam Nat LakeportJson.Parser.defaultMaxDepth →
    optParam Bool false → Except LakeportJson.JsonError LakeportJson.JsonTape
```

Single-thread fused 1-pass `USize` SWAR structural indexer (`0` heap allocations per node).

### `LakeportJson.JsonTape.index` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1192`

```lean
def LakeportJson.JsonTape.index : ByteArray → Except LakeportJson.JsonError LakeportJson.JsonTape
```

Build a zero-copy `JsonTape` over `b`, automatically using single-thread SWAR for `< 65536` bytes
and parallel 2-pass `Task.spawn` monoid indexing for `≥ 65536` bytes.

### `LakeportJson.JsonTape.indexString` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1203`

```lean
def LakeportJson.JsonTape.indexString : String → Except LakeportJson.JsonError LakeportJson.JsonTape
```

Build a `JsonTape` from a `String` (`O(1)` UTF-8 projection).

### `LakeportJson.JsonTape.root` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1212`

```lean
def LakeportJson.JsonTape.root : LakeportJson.JsonTape → LakeportJson.JsonCursor
```

Obtain a `JsonCursor` positioned at the root value of `t`.

## Namespace `LakeportJson.LexFast`

### `LakeportJson.LexFast.idPacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:94`

```lean
def LakeportJson.LexFast.idPacked : UInt8
```

### `LakeportJson.LexFast.plainPacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:95`

```lean
def LakeportJson.LexFast.plainPacked : UInt8
```

### `LakeportJson.LexFast.quotePacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:96`

```lean
def LakeportJson.LexFast.quotePacked : UInt8
```

### `LakeportJson.LexFast.bslashPacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:97`

```lean
def LakeportJson.LexFast.bslashPacked : UInt8
```

### `LakeportJson.LexFast.evalPacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:99`

```lean
def LakeportJson.LexFast.evalPacked : UInt8 → UInt8 → UInt8
```

### `LakeportJson.LexFast.compPacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:102`

```lean
def LakeportJson.LexFast.compPacked : UInt8 → UInt8 → UInt8
```

### `LakeportJson.LexFast.ofBytePacked` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:107`

```lean
def LakeportJson.LexFast.ofBytePacked : UInt8 → UInt8
```

### `LakeportJson.LexFast.decodeState` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:112`

```lean
def LakeportJson.LexFast.decodeState : UInt8 → LakeportJson.LexState
```

### `LakeportJson.LexFast.unpackTrans` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:117`

```lean
def LakeportJson.LexFast.unpackTrans : UInt8 → LakeportJson.LexTrans
```

### `LakeportJson.LexFast.summarizeLoopU` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:122`

```lean
def LakeportJson.LexFast.summarizeLoopU : (bs : ByteArray) → (lim : USize) → USize → UInt8 → lim.toNat ≤ bs.size → UInt8
```

## Namespace `LakeportJson.LexState`

<details>
<summary>Proofs / Theorems in `LakeportJson.LexState` (1)</summary>

- **`LakeportJson.LexState.ofNat_ctorIdx`** (proof, `packages/lakeport-json/src/LakeportJson/Monoid.lean:1`)
  ```lean
  theorem LakeportJson.LexState.ofNat_ctorIdx : ∀ (x : LakeportJson.LexState), LakeportJson.LexState.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `LakeportJson.LexTrans`

### `LakeportJson.LexTrans.id` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:53`

```lean
def LakeportJson.LexTrans.id : LakeportJson.LexTrans
```

Identity transition (`id s = s`).

### `LakeportJson.LexTrans.plainRun` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:57`

```lean
def LakeportJson.LexTrans.plainRun : LakeportJson.LexTrans
```

Constant transition of any non-empty run of bytes containing neither `"` nor `\`.

### `LakeportJson.LexTrans.eval` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:61`

```lean
def LakeportJson.LexTrans.eval : LakeportJson.LexTrans → LakeportJson.LexState → LakeportJson.LexState
```

Evaluate transition summary `t` on entry state `s`.

### `LakeportJson.LexTrans.comp` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:67`

```lean
def LakeportJson.LexTrans.comp : LakeportJson.LexTrans → LakeportJson.LexTrans → LakeportJson.LexTrans
```

Left-to-right sequential composition: apply `t1`, then apply `t2`.

### `LakeportJson.LexTrans.ofByte` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:73`

```lean
def LakeportJson.LexTrans.ofByte : UInt8 → LakeportJson.LexTrans
```

Transition summary of a single byte `b`.

<details>
<summary>Proofs / Theorems in `LakeportJson.LexTrans` (5)</summary>

- **`LakeportJson.LexTrans.eval_id`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:28`)
  ```lean
  theorem LakeportJson.LexTrans.eval_id : ∀ (s : LakeportJson.LexState), LakeportJson.LexTrans.id.eval s = s
  ```
- **`LakeportJson.LexTrans.eval_comp`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:32`)
  ```lean
  theorem LakeportJson.LexTrans.eval_comp : ∀ (a b : LakeportJson.LexTrans) (s : LakeportJson.LexState), (a.comp b).eval s = b.eval (a.eval s)
  ```
- **`LakeportJson.LexTrans.eval_ofByte`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:53`)
  ```lean
  theorem LakeportJson.LexTrans.eval_ofByte : ∀ (b : UInt8) (s : LakeportJson.LexState), (LakeportJson.LexTrans.ofByte b).eval s = LakeportJson.lexStep s b
  ```
- **`LakeportJson.LexTrans.ofByte_eq_plainRun`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:97`)
  ```lean
  theorem LakeportJson.LexTrans.ofByte_eq_plainRun : ∀ {b : UInt8}, b ≠ 34 → b ≠ 92 → LakeportJson.LexTrans.ofByte b = LakeportJson.LexTrans.plainRun
  ```
  SWAR fast-path soundness: any byte other than `"` (`0x22`) and `\` (`0x5C`) has transition `plainRun`.
- **`LakeportJson.LexTrans.plainRun_comp_plainRun`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:104`)
  ```lean
  theorem LakeportJson.LexTrans.plainRun_comp_plainRun : LakeportJson.LexTrans.plainRun.comp LakeportJson.LexTrans.plainRun = LakeportJson.LexTrans.plainRun
  ```

</details>

## Namespace `LakeportJson.NumberProofs`

<details>
<summary>Proofs / Theorems in `LakeportJson.NumberProofs` (1)</summary>

- **`LakeportJson.NumberProofs.toString_utf8_eq_toByteList`** (proof, `packages/lakeport-json/src/LakeportJson/Laws.lean:370`)
  ```lean
  theorem LakeportJson.NumberProofs.toString_utf8_eq_toByteList : ∀ (n : LakeportJson.JsonNumber), n.toString.toUTF8.data.toList = n.toByteList
  ```

</details>

## Namespace `LakeportJson.Parser`

### `LakeportJson.Parser.ContainerFrame` (inductive)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:230`

```lean
inductive LakeportJson.Parser.ContainerFrame : Type
```

Container frame on the explicit heap stack (eliminates recursion on JSON nesting depth).

**Constructors:**

- `arr` : `Array LakeportJson.Json → LakeportJson.Parser.ContainerFrame` (`packages/lakeport-json/src/LakeportJson/Parser.lean:232`)
- `objWaitKey` : `Array (String × LakeportJson.Json) → LakeportJson.Parser.ContainerFrame` (`packages/lakeport-json/src/LakeportJson/Parser.lean:233`)
- `objWaitVal` : `Array (String × LakeportJson.Json) → String → LakeportJson.Parser.ContainerFrame` (`packages/lakeport-json/src/LakeportJson/Parser.lean:234`)

### `LakeportJson.Parser.ParseMode` (inductive)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:237`

```lean
inductive LakeportJson.Parser.ParseMode : Type
```

**Constructors:**

- `expectValue` : `Bool → LakeportJson.Parser.ParseMode` (`packages/lakeport-json/src/LakeportJson/Parser.lean:238`)
- `expectObjKey` : `Bool → LakeportJson.Parser.ParseMode` (`packages/lakeport-json/src/LakeportJson/Parser.lean:239`)
- `afterValue` : `LakeportJson.Parser.ParseMode` (`packages/lakeport-json/src/LakeportJson/Parser.lean:240`)

### `LakeportJson.Parser.defaultMaxDepth` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:25`

```lean
def LakeportJson.Parser.defaultMaxDepth : Nat
```

Default maximum container nesting depth (`1024`).

### `LakeportJson.Parser.parseHexDigit` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:28`

```lean
def LakeportJson.Parser.parseHexDigit : UInt8 → Option Nat
```

### `LakeportJson.Parser.parseHex4` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:38`

```lean
def LakeportJson.Parser.parseHex4 : ByteArray → Nat → Option Nat
```

Parse 4 hex digits at `bs[pos .. pos + 4)` into `0 .. 0xFFFF`.

### `LakeportJson.Parser.pushCodepointUtf8` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:51`

```lean
def LakeportJson.Parser.pushCodepointUtf8 : ByteArray → Nat → ByteArray
```

Append a Unicode scalar value (`0 .. 0x10FFFF`, non-surrogate) as UTF-8 bytes.

### `LakeportJson.Parser.scanStringLoop` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:71`

```lean
def LakeportJson.Parser.scanStringLoop : ByteArray → Nat → Nat → Nat → Bool → Except (Nat × LakeportJson.JsonErrorKind) (Bool × Nat)
```

### `LakeportJson.Parser.scanStringToken` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:129`

```lean
def LakeportJson.Parser.scanStringToken : ByteArray → Nat → Except (Nat × LakeportJson.JsonErrorKind) (Bool × Nat)
```

Zero-allocation string scanner & validator starting at `quotePos` (`bs[quotePos] == '"'`).
Returns `(hasEscapes, nextPosAfterClosingQuote)` or `(errOffset, errKind)`.

### `LakeportJson.Parser.parseStringEscLoop` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:137`

```lean
def LakeportJson.Parser.parseStringEscLoop : ByteArray →
  Nat → Nat → Nat → Nat → ByteArray → Except (Nat × LakeportJson.JsonErrorKind) (String × Nat)
```

### `LakeportJson.Parser.parseStringAt` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:206`

```lean
def LakeportJson.Parser.parseStringAt : ByteArray → Nat → Except (Nat × LakeportJson.JsonErrorKind) (String × Nat)
```

Parse and decode a JSON string starting at `quotePos` (`bs[quotePos] == '"'`), assuming `bs`
has already been validated as strict UTF-8.

### `LakeportJson.Parser.deliverCompletedValue` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:242`

```lean
def LakeportJson.Parser.deliverCompletedValue : Array LakeportJson.Parser.ContainerFrame →
  LakeportJson.Json → Option LakeportJson.Json × Array LakeportJson.Parser.ContainerFrame
```

### `LakeportJson.Parser.finishOrContinue` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:257`

```lean
def LakeportJson.Parser.finishOrContinue : ByteArray →
  Nat → Nat → Option LakeportJson.Json → Option (Except LakeportJson.JsonError LakeportJson.Json)
```

### `LakeportJson.Parser.parseMainLoop` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:266`

```lean
def LakeportJson.Parser.parseMainLoop : ByteArray →
  Nat →
    Nat →
      Nat →
        Nat →
          LakeportJson.Parser.ParseMode →
            Array LakeportJson.Parser.ContainerFrame →
              Except LakeportJson.JsonError LakeportJson.Json
```

### `LakeportJson.Parser.parseBytesCoreSpec` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:441`

```lean
def LakeportJson.Parser.parseBytesCoreSpec : ByteArray →
  optParam Nat LakeportJson.Parser.defaultMaxDepth →
    optParam Bool false → Except LakeportJson.JsonError LakeportJson.Json
```

Kernel-reducible reference specification for `parseBytesCore`.

### `LakeportJson.Parser.parseBytesCore` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:985`

```lean
def LakeportJson.Parser.parseBytesCore : ByteArray →
  optParam Nat LakeportJson.Parser.defaultMaxDepth →
    optParam Bool false → Except LakeportJson.JsonError LakeportJson.Json
```

Parse `bs : ByteArray` (assumed already UTF-8 validated if `skipUtf8Check := true`)
into `Json` with maximum container depth `maxDepth`.

### `LakeportJson.Parser.parseStringCore` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:994`

```lean
def LakeportJson.Parser.parseStringCore : String → Except LakeportJson.JsonError LakeportJson.Json
```

Parse `s : String` directly on its UTF-8 buffer without a `s.toUTF8` copy on the fast path.

## Namespace `LakeportJson.Parser.FastDom`

### `LakeportJson.Parser.FastDom.ParseCtx` (structure)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:485`

```lean
structure LakeportJson.Parser.FastDom.ParseCtx : Type → Type
```

**Fields:**

- `rPos` : `{σ : Type} → LakeportJson.Parser.FastDom.ParseCtx σ → ST.Ref σ UInt32` (`packages/lakeport-json/src/LakeportJson/Parser.lean:486`)
- `kcMeta` : `{σ : Type} → LakeportJson.Parser.FastDom.ParseCtx σ → ST.Ref σ (Array UInt32)` (`packages/lakeport-json/src/LakeportJson/Parser.lean:487`)
- `kcStrs` : `{σ : Type} → LakeportJson.Parser.FastDom.ParseCtx σ → ST.Ref σ (Array String)` (`packages/lakeport-json/src/LakeportJson/Parser.lean:488`)

### `LakeportJson.Parser.FastDom.jNull` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:455`

```lean
def LakeportJson.Parser.FastDom.jNull : LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.jTrue` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:456`

```lean
def LakeportJson.Parser.FastDom.jTrue : LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.jFalse` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:457`

```lean
def LakeportJson.Parser.FastDom.jFalse : LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.jZero` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:458`

```lean
def LakeportJson.Parser.FastDom.jZero : LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.jEmptyArr` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:459`

```lean
def LakeportJson.Parser.FastDom.jEmptyArr : LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.jEmptyObj` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:460`

```lean
def LakeportJson.Parser.FastDom.jEmptyObj : LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.smallNumVals` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:462`

```lean
def LakeportJson.Parser.FastDom.smallNumVals : Array LakeportJson.Json
```

Persistent pre-allocated `Json.num` values for integers `-16 .. 1023`.

### `LakeportJson.Parser.FastDom.mkFastIntJson` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:469`

```lean
def LakeportJson.Parser.FastDom.mkFastIntJson : Bool → UInt64 → LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.sentinel32` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:474`

```lean
def LakeportJson.Parser.FastDom.sentinel32 : UInt32
```

`0xFFFFFFFF` constructed via shifts (`< 2^16` literals for 32-bit `wasm32` C codegen).

### `LakeportJson.Parser.FastDom.maxFastInputBytes` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:478`

```lean
def LakeportJson.Parser.FastDom.maxFastInputBytes : Nat
```

Max buffer size (`1 GiB`) eligible for 32-bit unboxed position ref (`< sentinel32` on both 32/64-bit).

### `LakeportJson.Parser.FastDom.initKcMeta` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:482`

```lean
def LakeportJson.Parser.FastDom.initKcMeta : Array UInt32
```

### `LakeportJson.Parser.FastDom.initKcStrs` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:483`

```lean
def LakeportJson.Parser.FastDom.initKcStrs : Array String
```

### `LakeportJson.Parser.FastDom.eqBytesStr` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:490`

```lean
def LakeportJson.Parser.FastDom.eqBytesStr : (s : String) → (lim : USize) → USize → USize → USize → lim.toNat ≤ s.utf8ByteSize → Bool
```

### `LakeportJson.Parser.FastDom.fastExtractClean` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:502`

```lean
def LakeportJson.Parser.FastDom.fastExtractClean : (s : String) →
  (lim : USize) → USize → (eOff : USize) → lim.toNat ≤ s.utf8ByteSize → eOff < lim → String
```

### `LakeportJson.Parser.FastDom.hexDigitU` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:526`

```lean
def LakeportJson.Parser.FastDom.hexDigitU : UInt8 → UInt32
```

### `LakeportJson.Parser.FastDom.readHex4Str` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:532`

```lean
def LakeportJson.Parser.FastDom.readHex4Str : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → UInt32
```

### `LakeportJson.Parser.FastDom.decodeEscStrLoop` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:552`

```lean
def LakeportJson.Parser.FastDom.decodeEscStrLoop : (s : String) → (lim : USize) → USize → USize → String → lim.toNat ≤ s.utf8ByteSize → String × USize
```

### `LakeportJson.Parser.FastDom.parseStrST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:603`

```lean
def LakeportJson.Parser.FastDom.parseStrST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      USize → LakeportJson.Parser.FastDom.ParseCtx σ → lim.toNat ≤ s.utf8ByteSize → ST σ String
```

### `LakeportJson.Parser.FastDom.parseKeyCachedST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:624`

```lean
def LakeportJson.Parser.FastDom.parseKeyCachedST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      USize → LakeportJson.Parser.FastDom.ParseCtx σ → lim.toNat ≤ s.utf8ByteSize → ST σ String
```

### `LakeportJson.Parser.FastDom.parseBigOrSciNumST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:675`

```lean
def LakeportJson.Parser.FastDom.parseBigOrSciNumST : {σ : Type} → String → USize → LakeportJson.Parser.FastDom.ParseCtx σ → ST σ LakeportJson.Json
```

Cold-path arbitrary-precision / scientific-notation number fallback on `s.toByteArray`.

### `LakeportJson.Parser.FastDom.parseNumST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:686`

```lean
def LakeportJson.Parser.FastDom.parseNumST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      USize →
        UInt8 →
          LakeportJson.Parser.FastDom.ParseCtx σ →
            lim.toNat ≤ s.utf8ByteSize → ST σ LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.matchLitTrue` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:763`

```lean
def LakeportJson.Parser.FastDom.matchLitTrue : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → Bool
```

### `LakeportJson.Parser.FastDom.matchLitNull` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:777`

```lean
def LakeportJson.Parser.FastDom.matchLitNull : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → Bool
```

### `LakeportJson.Parser.FastDom.matchLitFalse` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:791`

```lean
def LakeportJson.Parser.FastDom.matchLitFalse : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → Bool
```

### `LakeportJson.Parser.FastDom.parseValST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:810`

```lean
def LakeportJson.Parser.FastDom.parseValST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      Nat →
        LakeportJson.Parser.FastDom.ParseCtx σ → lim.toNat ≤ s.utf8ByteSize → ST σ LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.parseArrST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:874`

```lean
def LakeportJson.Parser.FastDom.parseArrST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      Nat →
        USize →
          Array LakeportJson.Json →
            LakeportJson.Parser.FastDom.ParseCtx σ →
              lim.toNat ≤ s.utf8ByteSize → ST σ LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.parseObjST` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:900`

```lean
def LakeportJson.Parser.FastDom.parseObjST : {σ : Type} →
  (s : String) →
    (lim : USize) →
      Nat →
        USize →
          Array (String × LakeportJson.Json) →
            LakeportJson.Parser.FastDom.ParseCtx σ →
              lim.toNat ≤ s.utf8ByteSize → ST σ LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.tryParseStringFast` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:943`

```lean
def LakeportJson.Parser.FastDom.tryParseStringFast : String → Nat → Option LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.parseStringFast` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:966`

```lean
def LakeportJson.Parser.FastDom.parseStringFast : String → Except LakeportJson.JsonError LakeportJson.Json
```

### `LakeportJson.Parser.FastDom.parseBytesCoreFast` (def)

- **Module:** `LakeportJson.Parser`
- **Source:** `packages/lakeport-json/src/LakeportJson/Parser.lean:971`

```lean
def LakeportJson.Parser.FastDom.parseBytesCoreFast : ByteArray →
  optParam Nat LakeportJson.Parser.defaultMaxDepth →
    optParam Bool false → Except LakeportJson.JsonError LakeportJson.Json
```

## Namespace `LakeportJson.Parser.FastDom.fastExtractClean`

<details>
<summary>Proofs / Theorems in `LakeportJson.Parser.FastDom.fastExtractClean` (1)</summary>

- **`LakeportJson.Parser.FastDom.fastExtractClean.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Parser.FastDom.fastExtractClean.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (bOff bOff_1 : USize), bOff = bOff_1 → ∀ (eOff eOff_1 : USize) (e_eOff : eOff = eOff_1) (hLim : lim.toNat ≤ s.utf8ByteSize) (he : eOff < lim), LakeportJson.Parser.FastDom.fastExtractClean s lim bOff eOff hLim he = LakeportJson.Parser.FastDom.fastExtractClean s_1 lim_1 bOff_1 eOff_1 ⋯ ⋯
  ```

</details>

## Namespace `LakeportJson.Parser.FastDom.parseKeyCachedST`

<details>
<summary>Proofs / Theorems in `LakeportJson.Parser.FastDom.parseKeyCachedST` (1)</summary>

- **`LakeportJson.Parser.FastDom.parseKeyCachedST.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Parser.FastDom.parseKeyCachedST.congr_simp : ∀ {σ : Type} (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (p p_1 : USize), p = p_1 → ∀ (ctx ctx_1 : LakeportJson.Parser.FastDom.ParseCtx σ), ctx = ctx_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize) (a a_1 : Void σ), a = a_1 → LakeportJson.Parser.FastDom.parseKeyCachedST s lim p ctx hLim a = LakeportJson.Parser.FastDom.parseKeyCachedST s_1 lim_1 p_1 ctx_1 ⋯ a_1
  ```

</details>

## Namespace `LakeportJson.Parser.FastDom.parseNumST`

<details>
<summary>Proofs / Theorems in `LakeportJson.Parser.FastDom.parseNumST` (1)</summary>

- **`LakeportJson.Parser.FastDom.parseNumST.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Parser.FastDom.parseNumST.congr_simp : ∀ {σ : Type} (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (pos pos_1 : USize), pos = pos_1 → ∀ (b0 b0_1 : UInt8), b0 = b0_1 → ∀ (ctx ctx_1 : LakeportJson.Parser.FastDom.ParseCtx σ), ctx = ctx_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize) (a a_1 : Void σ), a = a_1 → LakeportJson.Parser.FastDom.parseNumST s lim pos b0 ctx hLim a = LakeportJson.Parser.FastDom.parseNumST s_1 lim_1 pos_1 b0_1 ctx_1 ⋯ a_1
  ```

</details>

## Namespace `LakeportJson.Parser.FastDom.parseStrST`

<details>
<summary>Proofs / Theorems in `LakeportJson.Parser.FastDom.parseStrST` (1)</summary>

- **`LakeportJson.Parser.FastDom.parseStrST.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Parser.FastDom.parseStrST.congr_simp : ∀ {σ : Type} (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (p p_1 : USize), p = p_1 → ∀ (ctx ctx_1 : LakeportJson.Parser.FastDom.ParseCtx σ), ctx = ctx_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize) (a a_1 : Void σ), a = a_1 → LakeportJson.Parser.FastDom.parseStrST s lim p ctx hLim a = LakeportJson.Parser.FastDom.parseStrST s_1 lim_1 p_1 ctx_1 ⋯ a_1
  ```

</details>

## Namespace `LakeportJson.Parser.FastDom.readHex4Str`

<details>
<summary>Proofs / Theorems in `LakeportJson.Parser.FastDom.readHex4Str` (1)</summary>

- **`LakeportJson.Parser.FastDom.readHex4Str.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Parser.FastDom.readHex4Str.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (p0 p0_1 : USize), p0 = p0_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize), LakeportJson.Parser.FastDom.readHex4Str s lim p0 hLim = LakeportJson.Parser.FastDom.readHex4Str s_1 lim_1 p0_1 ⋯
  ```

</details>

## Namespace `LakeportJson.Serializer`

### `LakeportJson.Serializer.SerWork` (inductive)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:131`

```lean
inductive LakeportJson.Serializer.SerWork : Type
```

Work item for stack-safe iterative serialization.

**Constructors:**

- `val` : `LakeportJson.Json → Nat → LakeportJson.Serializer.SerWork` (`packages/lakeport-json/src/LakeportJson/Serializer.lean:133`)
- `arrStep` : `Array LakeportJson.Json → Nat → Nat → LakeportJson.Serializer.SerWork` (`packages/lakeport-json/src/LakeportJson/Serializer.lean:134`)
- `objStep` : `Array (String × LakeportJson.Json) → Nat → Nat → LakeportJson.Serializer.SerWork` (`packages/lakeport-json/src/LakeportJson/Serializer.lean:135`)

### `LakeportJson.Serializer.hexDigitLower` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:20`

```lean
def LakeportJson.Serializer.hexDigitLower : Nat → UInt8
```

### `LakeportJson.Serializer.hexCharLower` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:24`

```lean
def LakeportJson.Serializer.hexCharLower : UInt8 → Char
```

### `LakeportJson.Serializer.appendBytes` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:28`

```lean
def LakeportJson.Serializer.appendBytes : ByteArray → ByteArray → Nat → Nat → ByteArray
```

### `LakeportJson.Serializer.pushByteList` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:32`

```lean
def LakeportJson.Serializer.pushByteList : ByteArray → List UInt8 → ByteArray
```

### `LakeportJson.Serializer.pushRepeatedByte` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:36`

```lean
def LakeportJson.Serializer.pushRepeatedByte : ByteArray → Nat → UInt8 → ByteArray
```

### `LakeportJson.Serializer.collectRevDigitsLoop` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:41`

```lean
def LakeportJson.Serializer.collectRevDigitsLoop : Nat → Nat → Array UInt8 → Nat × Array UInt8
```

### `LakeportJson.Serializer.flushRevDigitsLoop` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:50`

```lean
def LakeportJson.Serializer.flushRevDigitsLoop : Array UInt8 → Nat → Nat → Nat → ByteArray → ByteArray
```

### `LakeportJson.Serializer.writeNatDigits` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:59`

```lean
def LakeportJson.Serializer.writeNatDigits : ByteArray → Nat → ByteArray
```

Append ASCII decimal representation of `n : Nat` directly into `out`.

### `LakeportJson.Serializer.pushSplitDigits` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:70`

```lean
def LakeportJson.Serializer.pushSplitDigits : ByteArray → Nat → Nat → List UInt8 → ByteArray
```

### `LakeportJson.Serializer.writeJsonNumber` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:76`

```lean
def LakeportJson.Serializer.writeJsonNumber : ByteArray → LakeportJson.JsonNumber → ByteArray
```

Write canonical RFC 8259 representation of `num : JsonNumber` into `out`.

### `LakeportJson.Serializer.writeEscapedLoop` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:92`

```lean
def LakeportJson.Serializer.writeEscapedLoop : ByteArray → Nat → Nat → Nat → ByteArray → ByteArray
```

### `LakeportJson.Serializer.writeEscapedString` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:120`

```lean
def LakeportJson.Serializer.writeEscapedString : ByteArray → String → ByteArray
```

Append RFC 8259 quoted & escaped UTF-8 string to `out` (kernel-reducible `ByteArray` spec).

### `LakeportJson.Serializer.litNull` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:127`

```lean
def LakeportJson.Serializer.litNull : ByteArray
```

### `LakeportJson.Serializer.litTrue` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:128`

```lean
def LakeportJson.Serializer.litTrue : ByteArray
```

### `LakeportJson.Serializer.litFalse` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:129`

```lean
def LakeportJson.Serializer.litFalse : ByteArray
```

### `LakeportJson.Serializer.writeIndent` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:137`

```lean
def LakeportJson.Serializer.writeIndent : ByteArray → Nat → ByteArray
```

### `LakeportJson.Serializer.serializeLoop` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:140`

```lean
def LakeportJson.Serializer.serializeLoop : Nat → Bool → Nat → List LakeportJson.Serializer.SerWork → ByteArray → ByteArray
```

### `LakeportJson.Serializer.toUTF8Spec` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:411`

```lean
def LakeportJson.Serializer.toUTF8Spec : LakeportJson.Json → ByteArray
```

Kernel-reducible reference specification for `toUTF8`.

### `LakeportJson.Serializer.toUTF8` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:415`

```lean
def LakeportJson.Serializer.toUTF8 : LakeportJson.Json → ByteArray
```

Serialize `j : Json` into compact UTF-8 bytes.

### `LakeportJson.Serializer.prettyToUTF8` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:420`

```lean
def LakeportJson.Serializer.prettyToUTF8 : LakeportJson.Json → optParam Nat 2 → ByteArray
```

Serialize `j : Json` into pretty-printed UTF-8 bytes with `indent` spaces per nesting level.

### `LakeportJson.Serializer.stringifySpec` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:424`

```lean
def LakeportJson.Serializer.stringifySpec : LakeportJson.Json → String
```

Kernel-reducible reference specification for `stringify`.

### `LakeportJson.Serializer.stringify` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:428`

```lean
def LakeportJson.Serializer.stringify : LakeportJson.Json → String
```

Serialize `j : Json` directly to compact RFC 8259 `String`.

## Namespace `LakeportJson.Serializer.FastSer`

### `LakeportJson.Serializer.FastSer.StackFrame` (inductive)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:293`

```lean
inductive LakeportJson.Serializer.FastSer.StackFrame : Type
```

**Constructors:**

- `arr` : `Array LakeportJson.Json → Nat → LakeportJson.Serializer.FastSer.StackFrame` (`packages/lakeport-json/src/LakeportJson/Serializer.lean:294`)
- `obj` : `Array (String × LakeportJson.Json) → Nat → LakeportJson.Serializer.FastSer.StackFrame` (`packages/lakeport-json/src/LakeportJson/Serializer.lean:295`)

### `LakeportJson.Serializer.FastSer.smallIntStrs` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:210`

```lean
def LakeportJson.Serializer.FastSer.smallIntStrs : Array String
```

Persistent pre-formatted strings for integers `-16 .. 1023` (zero runtime allocations).

### `LakeportJson.Serializer.FastSer.appendJsonNumberStr` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:218`

```lean
def LakeportJson.Serializer.FastSer.appendJsonNumberStr : String → LakeportJson.JsonNumber → String
```

### `LakeportJson.Serializer.FastSer.appendEscSlowLoop` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:232`

```lean
def LakeportJson.Serializer.FastSer.appendEscSlowLoop : (s : String) → (lim : USize) → USize → USize → String → lim.toNat ≤ s.utf8ByteSize → String
```

### `LakeportJson.Serializer.FastSer.appendQuotedStr` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:259`

```lean
def LakeportJson.Serializer.FastSer.appendQuotedStr : String → String → String
```

Zero-allocation SWAR string serializer: 1-`memcpy` fast path when unescaped!

### `LakeportJson.Serializer.FastSer.appendQuotedKeyColon` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:277`

```lean
def LakeportJson.Serializer.FastSer.appendQuotedKeyColon : String → String → String
```

Same as `appendQuotedStr`, plus trailing `:` for object keys (`"key":`).

### `LakeportJson.Serializer.FastSer.serHeapFallbackLoop` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:298`

```lean
def LakeportJson.Serializer.FastSer.serHeapFallbackLoop : Nat → Array LakeportJson.Serializer.FastSer.StackFrame → Option LakeportJson.Json → String → String
```

### `LakeportJson.Serializer.FastSer.serValBounded` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:343`

```lean
def LakeportJson.Serializer.FastSer.serValBounded : Nat → LakeportJson.Json → String → String
```

### `LakeportJson.Serializer.FastSer.serArrBounded` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:370`

```lean
def LakeportJson.Serializer.FastSer.serArrBounded : Nat → Array LakeportJson.Json → Nat → Nat → String → String
```

### `LakeportJson.Serializer.FastSer.serObjBounded` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:385`

```lean
def LakeportJson.Serializer.FastSer.serObjBounded : Nat → Array (String × LakeportJson.Json) → Nat → Nat → String → String
```

### `LakeportJson.Serializer.FastSer.stringifyFast` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:403`

```lean
def LakeportJson.Serializer.FastSer.stringifyFast : LakeportJson.Json → String
```

### `LakeportJson.Serializer.FastSer.toUTF8Fast` (def)

- **Module:** `LakeportJson.Serializer`
- **Source:** `packages/lakeport-json/src/LakeportJson/Serializer.lean:406`

```lean
def LakeportJson.Serializer.FastSer.toUTF8Fast : LakeportJson.Json → ByteArray
```

## Namespace `LakeportJson.StackSummary`

### `LakeportJson.StackSummary.empty` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:197`

```lean
def LakeportJson.StackSummary.empty : LakeportJson.StackSummary
```

### `LakeportJson.StackSummary.combine` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:199`

```lean
def LakeportJson.StackSummary.combine : LakeportJson.StackSummary → LakeportJson.StackSummary → LakeportJson.StackSummary
```

Associative bicyclic cancellation of adjacent `(closes, opens)` summaries.

### `LakeportJson.StackSummary.ofUnquotedByte` (def)

- **Module:** `LakeportJson.Monoid`
- **Source:** `packages/lakeport-json/src/LakeportJson/Monoid.lean:206`

```lean
def LakeportJson.StackSummary.ofUnquotedByte : UInt8 → LakeportJson.StackSummary
```

Single unquoted byte contribution (`{`/`[` opens, `}`/`]` closes).

## Namespace `LakeportJson.StreamFrameKind`

<details>
<summary>Proofs / Theorems in `LakeportJson.StreamFrameKind` (1)</summary>

- **`LakeportJson.StreamFrameKind.ofNat_ctorIdx`** (proof, `packages/lakeport-json/src/LakeportJson/Stream.lean:1`)
  ```lean
  theorem LakeportJson.StreamFrameKind.ofNat_ctorIdx : ∀ (x : LakeportJson.StreamFrameKind), LakeportJson.StreamFrameKind.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `LakeportJson.StreamInternal`

### `LakeportJson.StreamInternal.LineChunkSpec` (structure)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:300`

```lean
structure LakeportJson.StreamInternal.LineChunkSpec : Type
```

Byte range and starting line number of one NDJSON chunk for parallel line parsing.

**Fields:**

- `startByte` : `LakeportJson.StreamInternal.LineChunkSpec → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:302`)
- `stopByte` : `LakeportJson.StreamInternal.LineChunkSpec → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:303`)
- `startLine` : `LakeportJson.StreamInternal.LineChunkSpec → Nat` (`packages/lakeport-json/src/LakeportJson/Stream.lean:304`)

### `LakeportJson.StreamInternal.partitionLineChunks` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:307`

```lean
def LakeportJson.StreamInternal.partitionLineChunks : ByteArray → Nat → Array LakeportJson.StreamInternal.LineChunkSpec
```

Partition `b` on `\n` boundaries into chunks of at least `minChunkBytes` bytes.

### `LakeportJson.StreamInternal.parseLineRange` (def)

- **Module:** `LakeportJson.Stream`
- **Source:** `packages/lakeport-json/src/LakeportJson/Stream.lean:329`

```lean
def LakeportJson.StreamInternal.parseLineRange : ByteArray →
  LakeportJson.StreamInternal.LineChunkSpec →
    Except LakeportJson.JsonError (Array LakeportJson.Json)
```

Parse all non-blank NDJSON lines inside `[spec.startByte, spec.stopByte)`.

## Namespace `LakeportJson.Swar`

### `LakeportJson.Swar.broadcastByte` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:114`

```lean
def LakeportJson.Swar.broadcastByte : UInt8 → UInt64
```

Replicate an 8-bit constant across all 8 lanes of a `UInt64` without large literals.

### `LakeportJson.Swar.readWord64LE` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:121`

```lean
def LakeportJson.Swar.readWord64LE : ByteArray → Nat → UInt64
```

Read 8 bytes starting at `pos` in little-endian lane order (`pos + 8 ≤ bs.size`).

### `LakeportJson.Swar.hasZeroByte` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:132`

```lean
def LakeportJson.Swar.hasZeroByte : UInt64 → Bool
```

True iff at least one byte lane of `w` equals `0x00` (Mycroft test).

### `LakeportJson.Swar.hasByte` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:138`

```lean
def LakeportJson.Swar.hasByte : UInt64 → UInt8 → Bool
```

True iff at least one byte lane of `w` equals `target`.

### `LakeportJson.Swar.hasByteLt` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:142`

```lean
def LakeportJson.Swar.hasByteLt : UInt64 → UInt8 → Bool
```

True iff at least one byte lane of `w` is strictly less than `bound` (valid for `bound ≤ 0x80`).

### `LakeportJson.Swar.wordHasQuoteOrBackslash` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:148`

```lean
def LakeportJson.Swar.wordHasQuoteOrBackslash : UInt64 → Bool
```

True iff `w` contains `"` (`0x22`) or `\` (`0x5C`).

### `LakeportJson.Swar.wordNeedsStringStop` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:152`

```lean
def LakeportJson.Swar.wordNeedsStringStop : UInt64 → Bool
```

True iff `w` contains an ASCII control char (`< 0x20`), `"` (`0x22`), or `\` (`0x5C`).

### `LakeportJson.Swar.wordIsAscii` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:156`

```lean
def LakeportJson.Swar.wordIsAscii : UInt64 → Bool
```

True iff `w` consists exclusively of 7-bit ASCII bytes (`< 0x80`).

### `LakeportJson.Swar.isWsByte` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:160`

```lean
def LakeportJson.Swar.isWsByte : UInt8 → Bool
```

RFC 8259 whitespace predicate (`SP`, `HTAB`, `LF`, `CR`).

### `LakeportJson.Swar.ugetBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:166`

```lean
def LakeportJson.Swar.ugetBA : (bs : ByteArray) → (lim i : USize) → lim.toNat ≤ bs.size → i < lim → UInt8
```

### `LakeportJson.Swar.ugetS` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:169`

```lean
def LakeportJson.Swar.ugetS : (s : String) → (lim i : USize) → lim.toNat ≤ s.utf8ByteSize → i < lim → UInt8
```

### `LakeportJson.Swar.readWord8BA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:172`

```lean
def LakeportJson.Swar.readWord8BA : (bs : ByteArray) → (lim i : USize) → lim.toNat ≤ bs.size → 8 ≤ lim.toNat → i ≤ lim - 8 → UInt64
```

### `LakeportJson.Swar.readWord8Str` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:185`

```lean
def LakeportJson.Swar.readWord8Str : (s : String) → (lim i : USize) → lim.toNat ≤ s.utf8ByteSize → 8 ≤ lim.toNat → i ≤ lim - 8 → UInt64
```

### `LakeportJson.Swar.scanSafeWordsBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:198`

```lean
def LakeportJson.Swar.scanSafeWordsBA : (bs : ByteArray) →
  (lim stop8 : USize) → USize → lim.toNat ≤ bs.size → 8 ≤ lim.toNat → stop8 = lim - 8 → USize
```

### `LakeportJson.Swar.scanSafeTailBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:209`

```lean
def LakeportJson.Swar.scanSafeTailBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → USize
```

### `LakeportJson.Swar.scanSafeRunBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:219`

```lean
def LakeportJson.Swar.scanSafeRunBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → USize
```

### `LakeportJson.Swar.scanSafeWordsStr` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:226`

```lean
def LakeportJson.Swar.scanSafeWordsStr : (s : String) →
  (lim stop8 : USize) → USize → lim.toNat ≤ s.utf8ByteSize → 8 ≤ lim.toNat → stop8 = lim - 8 → USize
```

### `LakeportJson.Swar.scanSafeTailStr` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:237`

```lean
def LakeportJson.Swar.scanSafeTailStr : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → USize
```

### `LakeportJson.Swar.scanSafeRunStr` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:247`

```lean
def LakeportJson.Swar.scanSafeRunStr : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → USize
```

### `LakeportJson.Swar.skipWsSlowBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:254`

```lean
def LakeportJson.Swar.skipWsSlowBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → USize
```

### `LakeportJson.Swar.skipWsFastBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:277`

```lean
def LakeportJson.Swar.skipWsFastBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → USize
```

2-instruction fast path for compact JSON (`b > 0x20`), falling back to 8-byte SWAR whitespace skip.

### `LakeportJson.Swar.skipWsSlowStr` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:286`

```lean
def LakeportJson.Swar.skipWsSlowStr : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → USize
```

### `LakeportJson.Swar.skipWsFastStr` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:309`

```lean
def LakeportJson.Swar.skipWsFastStr : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → USize
```

### `LakeportJson.Swar.skipDigitsBA` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:317`

```lean
def LakeportJson.Swar.skipDigitsBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → USize
```

### `LakeportJson.Swar.skipDigitsStr` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:325`

```lean
def LakeportJson.Swar.skipDigitsStr : (s : String) → (lim : USize) → USize → lim.toNat ≤ s.utf8ByteSize → USize
```

### `LakeportJson.Swar.accumDigitsU64Str` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:333`

```lean
def LakeportJson.Swar.accumDigitsU64Str : (s : String) → (stop : USize) → USize → UInt64 → stop.toNat ≤ s.utf8ByteSize → UInt64
```

### `LakeportJson.Swar.scanSafeWordsLoop` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:343`

```lean
def LakeportJson.Swar.scanSafeWordsLoop : ByteArray → Nat → Nat → Nat → Nat
```

### `LakeportJson.Swar.scanSafeTailLoop` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:355`

```lean
def LakeportJson.Swar.scanSafeTailLoop : ByteArray → Nat → Nat → Nat → Nat
```

### `LakeportJson.Swar.scanSafeStringRunFast` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:368`

```lean
def LakeportJson.Swar.scanSafeStringRunFast : ByteArray → Nat → Nat → Nat
```

### `LakeportJson.Swar.scanSafeStringRun` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:381`

```lean
def LakeportJson.Swar.scanSafeStringRun : ByteArray → Nat → Nat → Nat
```

SWAR scanner for unescaped string/serialization runs in `[start, stop)`.
Stops at the first byte `< 0x20`, `"` (`0x22`), or `\` (`0x5C`), or at `min stop bs.size`.

### `LakeportJson.Swar.skipWhitespaceLoop` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:394`

```lean
def LakeportJson.Swar.skipWhitespaceLoop : ByteArray → UInt64 → Nat → Nat → Nat → Nat
```

### `LakeportJson.Swar.skipWhitespaceFast` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:405`

```lean
def LakeportJson.Swar.skipWhitespaceFast : ByteArray → Nat → Nat → Nat
```

### `LakeportJson.Swar.skipWhitespace` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:417`

```lean
def LakeportJson.Swar.skipWhitespace : ByteArray → Nat → Nat → Nat
```

Fast SWAR + byte-level RFC 8259 whitespace skipper over `[start, stop)`.

### `LakeportJson.Swar.isContByte` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:426`

```lean
def LakeportJson.Swar.isContByte : UInt8 → Bool
```

### `LakeportJson.Swar.validateUtf8Loop` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:429`

```lean
def LakeportJson.Swar.validateUtf8Loop : ByteArray → Nat → Nat → Nat → Option Nat
```

### `LakeportJson.Swar.validateUtf8Slice` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:502`

```lean
def LakeportJson.Swar.validateUtf8Slice : ByteArray → Nat → Nat → Option Nat
```

SWAR-accelerated RFC 3629 UTF-8 validator over `[start, stop)`.
Returns `none` if valid UTF-8, or `some badOffset` pointing to the first invalid sequence.

### `LakeportJson.Swar.validateUtf8Fast` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:511`

```lean
def LakeportJson.Swar.validateUtf8Fast : ByteArray → Option Nat
```

C-runtime fast-path UTF-8 check (`lean_string_validate_utf8`), locating exact `badOffset` on cold error path.

### `LakeportJson.Swar.validateUtf8` (def)

- **Module:** `LakeportJson.Swar`
- **Source:** `packages/lakeport-json/src/LakeportJson/Swar.lean:516`

```lean
def LakeportJson.Swar.validateUtf8 : ByteArray → Option Nat
```

Validate an entire `ByteArray` as strict RFC 3629 UTF-8.

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar` (7)</summary>

- **`LakeportJson.Swar.usize_pred_lt`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:22`)
  ```lean
  theorem LakeportJson.Swar.usize_pred_lt : ∀ {fuel : USize}, ¬(fuel == 0) = true → (fuel - 1).toNat < fuel.toNat
  ```
- **`LakeportJson.Swar.usize_step8`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:32`)
  ```lean
  theorem LakeportJson.Swar.usize_step8 : ∀ {i lim : USize}, 8 ≤ lim.toNat → i ≤ lim - 8 → lim.toNat - (i + 8).toNat < lim.toNat - i.toNat
  ```
- **`LakeportJson.Swar.usize_step1`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:49`)
  ```lean
  theorem LakeportJson.Swar.usize_step1 : ∀ {i lim : USize}, i < lim → lim.toNat - (i + 1).toNat < lim.toNat - i.toNat
  ```
- **`LakeportJson.Swar.usize_add_lt_ba`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:60`)
  ```lean
  theorem LakeportJson.Swar.usize_add_lt_ba : ∀ {i lim : USize} (k : Nat) {bs : ByteArray}, lim.toNat ≤ bs.size → 8 ≤ lim.toNat → k < 8 → i ≤ lim - 8 → (i + USize.ofNat k).toNat < bs.size
  ```
- **`LakeportJson.Swar.usize_zero_lt_ba`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:80`)
  ```lean
  theorem LakeportJson.Swar.usize_zero_lt_ba : ∀ {i lim : USize} {bs : ByteArray}, lim.toNat ≤ bs.size → 8 ≤ lim.toNat → i ≤ lim - 8 → i.toNat < bs.size
  ```
- **`LakeportJson.Swar.usize_add_lt_str`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:86`)
  ```lean
  theorem LakeportJson.Swar.usize_add_lt_str : ∀ {i lim : USize} (k : Nat) {s : String}, lim.toNat ≤ s.utf8ByteSize → 8 ≤ lim.toNat → k < 8 → i ≤ lim - 8 → (i + USize.ofNat k).toNat < s.utf8ByteSize
  ```
- **`LakeportJson.Swar.usize_zero_lt_str`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:106`)
  ```lean
  theorem LakeportJson.Swar.usize_zero_lt_str : ∀ {i lim : USize} {s : String}, lim.toNat ≤ s.utf8ByteSize → 8 ≤ lim.toNat → i ≤ lim - 8 → i.toNat < s.utf8ByteSize
  ```

</details>

## Namespace `LakeportJson.Swar.scanSafeRunBA`

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar.scanSafeRunBA` (1)</summary>

- **`LakeportJson.Swar.scanSafeRunBA.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem LakeportJson.Swar.scanSafeRunBA.congr_simp : ∀ (bs bs_1 : ByteArray) (e_bs : bs = bs_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (start start_1 : USize), start = start_1 → ∀ (hLim : lim.toNat ≤ bs.size), LakeportJson.Swar.scanSafeRunBA bs lim start hLim = LakeportJson.Swar.scanSafeRunBA bs_1 lim_1 start_1 ⋯
  ```

</details>

## Namespace `LakeportJson.Swar.scanSafeRunStr`

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar.scanSafeRunStr` (2)</summary>

- **`LakeportJson.Swar.scanSafeRunStr.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Swar.scanSafeRunStr.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (start start_1 : USize), start = start_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize), LakeportJson.Swar.scanSafeRunStr s lim start hLim = LakeportJson.Swar.scanSafeRunStr s_1 lim_1 start_1 ⋯
  ```
- **`LakeportJson.Swar.scanSafeRunStr.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Serializer.lean:1`)
  ```lean
  theorem LakeportJson.Swar.scanSafeRunStr.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (start start_1 : USize), start = start_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize), LakeportJson.Swar.scanSafeRunStr s lim start hLim = LakeportJson.Swar.scanSafeRunStr s_1 lim_1 start_1 ⋯
  ```

</details>

## Namespace `LakeportJson.Swar.skipWsFastBA`

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar.skipWsFastBA` (1)</summary>

- **`LakeportJson.Swar.skipWsFastBA.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem LakeportJson.Swar.skipWsFastBA.congr_simp : ∀ (bs bs_1 : ByteArray) (e_bs : bs = bs_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (i i_1 : USize), i = i_1 → ∀ (hLim : lim.toNat ≤ bs.size), LakeportJson.Swar.skipWsFastBA bs lim i hLim = LakeportJson.Swar.skipWsFastBA bs_1 lim_1 i_1 ⋯
  ```

</details>

## Namespace `LakeportJson.Swar.skipWsFastStr`

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar.skipWsFastStr` (1)</summary>

- **`LakeportJson.Swar.skipWsFastStr.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Parser.lean:1`)
  ```lean
  theorem LakeportJson.Swar.skipWsFastStr.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (i i_1 : USize), i = i_1 → ∀ (hLim : lim.toNat ≤ s.utf8ByteSize), LakeportJson.Swar.skipWsFastStr s lim i hLim = LakeportJson.Swar.skipWsFastStr s_1 lim_1 i_1 ⋯
  ```

</details>

## Namespace `LakeportJson.Swar.ugetBA`

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar.ugetBA` (1)</summary>

- **`LakeportJson.Swar.ugetBA.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Monoid.lean:1`)
  ```lean
  theorem LakeportJson.Swar.ugetBA.congr_simp : ∀ (bs bs_1 : ByteArray) (e_bs : bs = bs_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (i i_1 : USize) (e_i : i = i_1) (hLim : lim.toNat ≤ bs.size) (hi : i < lim), LakeportJson.Swar.ugetBA bs lim i hLim hi = LakeportJson.Swar.ugetBA bs_1 lim_1 i_1 ⋯ ⋯
  ```

</details>

## Namespace `LakeportJson.Swar.ugetS`

<details>
<summary>Proofs / Theorems in `LakeportJson.Swar.ugetS` (1)</summary>

- **`LakeportJson.Swar.ugetS.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Swar.lean:1`)
  ```lean
  theorem LakeportJson.Swar.ugetS.congr_simp : ∀ (s s_1 : String) (e_s : s = s_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (i i_1 : USize) (e_i : i = i_1) (hLim : lim.toNat ≤ s.utf8ByteSize) (hi : i < lim), LakeportJson.Swar.ugetS s lim i hLim hi = LakeportJson.Swar.ugetS s_1 lim_1 i_1 ⋯ ⋯
  ```

</details>

## Namespace `LakeportJson.TapeInternal`

### `LakeportJson.TapeInternal.ChunkScanResult` (structure)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:74`

```lean
structure LakeportJson.TapeInternal.ChunkScanResult : Type
```

Per-chunk Stage 1 scan output (`tokens` stores 2 `UInt32` words `(w0, w1)` per raw token).

**Fields:**

- `tokens` : `LakeportJson.TapeInternal.ChunkScanResult → Array UInt32` (`packages/lakeport-json/src/LakeportJson/Tape.lean:76`)
- `stackSum` : `LakeportJson.TapeInternal.ChunkScanResult → LakeportJson.StackSummary` (`packages/lakeport-json/src/LakeportJson/Tape.lean:77`)
- `firstErr` : `LakeportJson.TapeInternal.ChunkScanResult → Option (Nat × LakeportJson.JsonErrorKind)` (`packages/lakeport-json/src/LakeportJson/Tape.lean:78`)

### `LakeportJson.TapeInternal.AsmState` (structure)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:725`

```lean
structure LakeportJson.TapeInternal.AsmState : Type → Type
```

**Fields:**

- `rNodes` : `{σ : Type} → LakeportJson.TapeInternal.AsmState σ → ST.Ref σ (Array UInt32)` (`packages/lakeport-json/src/LakeportJson/Tape.lean:726`)
- `rStack` : `{σ : Type} → LakeportJson.TapeInternal.AsmState σ → ST.Ref σ (Array UInt32)` (`packages/lakeport-json/src/LakeportJson/Tape.lean:727`)
- `rCnt` : `{σ : Type} → LakeportJson.TapeInternal.AsmState σ → ST.Ref σ UInt32` (`packages/lakeport-json/src/LakeportJson/Tape.lean:728`)
- `rMode` : `{σ : Type} → LakeportJson.TapeInternal.AsmState σ → ST.Ref σ UInt8` (`packages/lakeport-json/src/LakeportJson/Tape.lean:729`)

### `LakeportJson.TapeInternal.tagNull` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:28`

```lean
def LakeportJson.TapeInternal.tagNull : UInt32
```

### `LakeportJson.TapeInternal.tagFalse` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:29`

```lean
def LakeportJson.TapeInternal.tagFalse : UInt32
```

### `LakeportJson.TapeInternal.tagTrue` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:30`

```lean
def LakeportJson.TapeInternal.tagTrue : UInt32
```

### `LakeportJson.TapeInternal.tagNum` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:31`

```lean
def LakeportJson.TapeInternal.tagNum : UInt32
```

### `LakeportJson.TapeInternal.tagStrClean` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:32`

```lean
def LakeportJson.TapeInternal.tagStrClean : UInt32
```

### `LakeportJson.TapeInternal.tagStrEsc` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:33`

```lean
def LakeportJson.TapeInternal.tagStrEsc : UInt32
```

### `LakeportJson.TapeInternal.tagArrOpen` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:34`

```lean
def LakeportJson.TapeInternal.tagArrOpen : UInt32
```

### `LakeportJson.TapeInternal.tagArrClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:35`

```lean
def LakeportJson.TapeInternal.tagArrClose : UInt32
```

### `LakeportJson.TapeInternal.tagObjOpen` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:36`

```lean
def LakeportJson.TapeInternal.tagObjOpen : UInt32
```

### `LakeportJson.TapeInternal.tagObjClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:37`

```lean
def LakeportJson.TapeInternal.tagObjClose : UInt32
```

### `LakeportJson.TapeInternal.rawArrOpen` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:40`

```lean
def LakeportJson.TapeInternal.rawArrOpen : UInt32
```

### `LakeportJson.TapeInternal.rawArrClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:41`

```lean
def LakeportJson.TapeInternal.rawArrClose : UInt32
```

### `LakeportJson.TapeInternal.rawObjOpen` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:42`

```lean
def LakeportJson.TapeInternal.rawObjOpen : UInt32
```

### `LakeportJson.TapeInternal.rawObjClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:43`

```lean
def LakeportJson.TapeInternal.rawObjClose : UInt32
```

### `LakeportJson.TapeInternal.rawColon` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:44`

```lean
def LakeportJson.TapeInternal.rawColon : UInt32
```

### `LakeportJson.TapeInternal.rawComma` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:45`

```lean
def LakeportJson.TapeInternal.rawComma : UInt32
```

### `LakeportJson.TapeInternal.mask28_32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:47`

```lean
def LakeportJson.TapeInternal.mask28_32 : UInt32
```

### `LakeportJson.TapeInternal.mask31_32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:48`

```lean
def LakeportJson.TapeInternal.mask31_32 : UInt32
```

### `LakeportJson.TapeInternal.objFlag32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:49`

```lean
def LakeportJson.TapeInternal.objFlag32 : UInt32
```

### `LakeportJson.TapeInternal.packW0` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:51`

```lean
def LakeportJson.TapeInternal.packW0 : UInt32 → Nat → UInt32
```

### `LakeportJson.TapeInternal.packW0U32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:54`

```lean
def LakeportJson.TapeInternal.packW0U32 : UInt32 → UInt32 → UInt32
```

### `LakeportJson.TapeInternal.wordTag32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:57`

```lean
def LakeportJson.TapeInternal.wordTag32 : UInt32 → UInt32
```

### `LakeportJson.TapeInternal.wordLo28_32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:60`

```lean
def LakeportJson.TapeInternal.wordLo28_32 : UInt32 → Nat
```

### `LakeportJson.TapeInternal.pushNode32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:63`

```lean
def LakeportJson.TapeInternal.pushNode32 : Array UInt32 → UInt32 → UInt32 → Array UInt32
```

### `LakeportJson.TapeInternal.isDelimiterOrQuote` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:66`

```lean
def LakeportJson.TapeInternal.isDelimiterOrQuote : UInt8 → Bool
```

True if `b` is whitespace, structural punctuation, or `"` (terminates scalar clusters).

### `LakeportJson.TapeInternal.isScalarByte` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:71`

```lean
def LakeportJson.TapeInternal.isScalarByte : UInt8 → Bool
```

### `LakeportJson.TapeInternal.scanOneScalar` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:81`

```lean
def LakeportJson.TapeInternal.scanOneScalar : ByteArray → Nat → Nat → Except (Nat × LakeportJson.JsonErrorKind) (UInt32 × UInt32 × Nat)
```

Scan a single scalar token starting at `pos` inside an unquoted scalar cluster.

### `LakeportJson.TapeInternal.skipMidStringLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:131`

```lean
def LakeportJson.TapeInternal.skipMidStringLoop : ByteArray → Nat → Nat → Nat → LakeportJson.LexState → Nat × LakeportJson.LexState
```

### `LakeportJson.TapeInternal.skipMidScalarLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:147`

```lean
def LakeportJson.TapeInternal.skipMidScalarLoop : ByteArray → Nat → Nat → Nat → Nat
```

### `LakeportJson.TapeInternal.scanClusterWithToks` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:156`

```lean
def LakeportJson.TapeInternal.scanClusterWithToks : ByteArray →
  Nat → Nat → Nat → Array UInt32 → Array UInt32 × Nat × Option (Nat × LakeportJson.JsonErrorKind)
```

### `LakeportJson.TapeInternal.scanChunkMainLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:169`

```lean
def LakeportJson.TapeInternal.scanChunkMainLoop : ByteArray →
  Nat →
    Nat →
      Nat →
        Nat → Array UInt32 → LakeportJson.StackSummary → LakeportJson.TapeInternal.ChunkScanResult
```

### `LakeportJson.TapeInternal.scanChunkSpec` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:217`

```lean
def LakeportJson.TapeInternal.scanChunkSpec : ByteArray → LakeportJson.ChunkSpan → LakeportJson.TapeInternal.ChunkScanResult
```

Pure `Nat` kernel-reducible specification of Stage 1 chunk scanning.

### `LakeportJson.TapeInternal.readHex4BA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:245`

```lean
def LakeportJson.TapeInternal.readHex4BA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → UInt32
```

### `LakeportJson.TapeInternal.escBit64` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:265`

```lean
def LakeportJson.TapeInternal.escBit64 : UInt64
```

RFC 8259 string end scanner with full `\uXXXX` + UTF-16 surrogate pair validation over `ByteArray`.
Returns `(endAfterCloseQuote, hasEsc)`, or `(0, false)` on any string syntax error.

### `LakeportJson.TapeInternal.posMask64` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:270`

```lean
def LakeportJson.TapeInternal.posMask64 : UInt64
```

### `LakeportJson.TapeInternal.scanStrEndBA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:272`

```lean
def LakeportJson.TapeInternal.scanStrEndBA : (bs : ByteArray) → (lim : USize) → USize → USize → Bool → lim.toNat ≤ bs.size → UInt64
```

### `LakeportJson.TapeInternal.scanNumberEndBA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:316`

```lean
def LakeportJson.TapeInternal.scanNumberEndBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → USize
```

Strict RFC 8259 number span scanner over `ByteArray` (`USize` registers, zero allocations).

### `LakeportJson.TapeInternal.matchTrueBA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:368`

```lean
def LakeportJson.TapeInternal.matchTrueBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → Bool
```

### `LakeportJson.TapeInternal.matchNullBA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:382`

```lean
def LakeportJson.TapeInternal.matchNullBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → Bool
```

### `LakeportJson.TapeInternal.matchFalseBA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:396`

```lean
def LakeportJson.TapeInternal.matchFalseBA : (bs : ByteArray) → (lim : USize) → USize → lim.toNat ≤ bs.size → Bool
```

### `LakeportJson.TapeInternal.trailingScalarClusterBA` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:414`

```lean
def LakeportJson.TapeInternal.trailingScalarClusterBA : (bs : ByteArray) → (totU : USize) → USize → totU.toNat ≤ bs.size → Bool
```

### `LakeportJson.TapeInternal.scanChunkFastLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:421`

```lean
def LakeportJson.TapeInternal.scanChunkFastLoop : (bs : ByteArray) →
  (stopU totU : USize) →
    USize →
      USize →
        USize →
          USize →
            Array UInt32 →
              stopU.toNat ≤ bs.size →
                totU.toNat ≤ bs.size → Option (Array UInt32 × LakeportJson.StackSummary)
```

### `LakeportJson.TapeInternal.scanChunkFast` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:496`

```lean
def LakeportJson.TapeInternal.scanChunkFast : ByteArray → LakeportJson.ChunkSpan → LakeportJson.TapeInternal.ChunkScanResult
```

### `LakeportJson.TapeInternal.scanChunk` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:530`

```lean
def LakeportJson.TapeInternal.scanChunk : ByteArray → LakeportJson.ChunkSpan → LakeportJson.TapeInternal.ChunkScanResult
```

Stage 1 chunk scanner:
Given `span = { start, stop, entryState }`, extracts all tokens whose opening byte lies in `[start, stop)`.

### `LakeportJson.TapeInternal.modeExpectValNoClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:539`

```lean
def LakeportJson.TapeInternal.modeExpectValNoClose : UInt8
```

### `LakeportJson.TapeInternal.modeExpectValClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:540`

```lean
def LakeportJson.TapeInternal.modeExpectValClose : UInt8
```

### `LakeportJson.TapeInternal.modeExpectKeyNoClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:541`

```lean
def LakeportJson.TapeInternal.modeExpectKeyNoClose : UInt8
```

### `LakeportJson.TapeInternal.modeExpectKeyClose` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:542`

```lean
def LakeportJson.TapeInternal.modeExpectKeyClose : UInt8
```

### `LakeportJson.TapeInternal.modeExpectColon` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:543`

```lean
def LakeportJson.TapeInternal.modeExpectColon : UInt8
```

### `LakeportJson.TapeInternal.modeAfterValue` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:544`

```lean
def LakeportJson.TapeInternal.modeAfterValue : UInt8
```

### `LakeportJson.TapeInternal.modeDoneRoot` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:545`

```lean
def LakeportJson.TapeInternal.modeDoneRoot : UInt8
```

### `LakeportJson.TapeInternal.pushOpenFrame32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:547`

```lean
def LakeportJson.TapeInternal.pushOpenFrame32 : Array UInt32 → Bool → UInt32 → Array UInt32
```

Push open container frame `(flag|openNodeIdx, count)` onto `stack : Array UInt32` (2 words per frame).

### `LakeportJson.TapeInternal.bumpTopCount32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:552`

```lean
def LakeportJson.TapeInternal.bumpTopCount32 : Array UInt32 → Array UInt32
```

### `LakeportJson.TapeInternal.countTotalTokensLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:556`

```lean
def LakeportJson.TapeInternal.countTotalTokensLoop : Array LakeportJson.TapeInternal.ChunkScanResult → Nat → Nat → Nat → Nat
```

### `LakeportJson.TapeInternal.assembleChunkToksLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:565`

```lean
def LakeportJson.TapeInternal.assembleChunkToksLoop : ByteArray →
  Nat →
    Array UInt32 →
      Nat →
        Nat →
          Array UInt32 →
            Array UInt32 →
              UInt8 → Except LakeportJson.JsonError (Array UInt32 × Array UInt32 × UInt8)
```

### `LakeportJson.TapeInternal.assembleChunksLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:676`

```lean
def LakeportJson.TapeInternal.assembleChunksLoop : ByteArray →
  Nat →
    Array LakeportJson.TapeInternal.ChunkScanResult →
      Nat →
        Nat →
          Array UInt32 → Array UInt32 → UInt8 → Except LakeportJson.JsonError (Array UInt32 × UInt8)
```

### `LakeportJson.TapeInternal.assembleTapeSpec` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:698`

```lean
def LakeportJson.TapeInternal.assembleTapeSpec : ByteArray →
  Array LakeportJson.TapeInternal.ChunkScanResult →
    optParam Nat LakeportJson.Parser.defaultMaxDepth → Except LakeportJson.JsonError (Array UInt32)
```

Pure `Nat` kernel-reducible specification of Stage 2 tape assembly.

### `LakeportJson.TapeInternal.pushOpenFrameReg` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:708`

```lean
def LakeportJson.TapeInternal.pushOpenFrameReg : Array UInt32 → Bool → UInt32 → UInt32 → Array UInt32
```

### `LakeportJson.TapeInternal.patchClose32` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:712`

```lean
def LakeportJson.TapeInternal.patchClose32 : Array UInt32 → USize → UInt32 → UInt32 → UInt32 → Array UInt32
```

### `LakeportJson.TapeInternal.assembleFastToksLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:731`

```lean
def LakeportJson.TapeInternal.assembleFastToksLoop : {σ : Type} →
  (toks : Array UInt32) →
    (tLen : USize) →
      USize →
        USize →
          USize →
            UInt8 →
              UInt32 →
                Array UInt32 →
                  Array UInt32 →
                    LakeportJson.TapeInternal.AsmState σ → tLen.toNat ≤ toks.size → ST σ Bool
```

### `LakeportJson.TapeInternal.assembleTapeFast` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:840`

```lean
def LakeportJson.TapeInternal.assembleTapeFast : ByteArray →
  Array LakeportJson.TapeInternal.ChunkScanResult →
    optParam Nat LakeportJson.Parser.defaultMaxDepth → Except LakeportJson.JsonError (Array UInt32)
```

### `LakeportJson.TapeInternal.assembleTape` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:882`

```lean
def LakeportJson.TapeInternal.assembleTape : ByteArray →
  Array LakeportJson.TapeInternal.ChunkScanResult →
    optParam Nat LakeportJson.Parser.defaultMaxDepth → Except LakeportJson.JsonError (Array UInt32)
```

Stage 2 tape assembler: validates RFC 8259 structural grammar across `chunks` left-to-right
and emits the flat `Array UInt32` tape (`2` unboxed `UInt32` words per node).

### `LakeportJson.TapeInternal.tape32Loop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:893`

```lean
def LakeportJson.TapeInternal.tape32Loop : (bs : ByteArray) →
  (lim : USize) →
    USize →
      USize →
        USize →
          UInt8 → UInt32 → Array UInt32 → Array UInt32 → lim.toNat ≤ bs.size → Option (Array UInt32)
```

### `LakeportJson.TapeInternal.decodeTapeString` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1043`

```lean
def LakeportJson.TapeInternal.decodeTapeString : ByteArray → UInt32 → UInt32 → Option String
```

Decode a string node (`tagStrClean` or `tagStrEsc`) from `source`.

### `LakeportJson.TapeInternal.byteSliceEqLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1057`

```lean
def LakeportJson.TapeInternal.byteSliceEqLoop : ByteArray → Nat → ByteArray → Nat → Nat → Nat → Bool
```

### `LakeportJson.TapeInternal.tapeKeyMatches` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1069`

```lean
def LakeportJson.TapeInternal.tapeKeyMatches : ByteArray → UInt32 → UInt32 → String → ByteArray → Bool
```

Zero-allocation byte-equality check for matching an object key node against `target : ByteArray`.

### `LakeportJson.TapeInternal.spawnScanTasksLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1084`

```lean
def LakeportJson.TapeInternal.spawnScanTasksLoop : ByteArray →
  Array LakeportJson.ChunkSpan →
    Nat →
      Nat →
        Array (Task LakeportJson.TapeInternal.ChunkScanResult) →
          Array (Task LakeportJson.TapeInternal.ChunkScanResult)
```

### `LakeportJson.TapeInternal.collectScanResultsLoop` (def)

- **Module:** `LakeportJson.Tape`
- **Source:** `packages/lakeport-json/src/LakeportJson/Tape.lean:1096`

```lean
def LakeportJson.TapeInternal.collectScanResultsLoop : Array (Task LakeportJson.TapeInternal.ChunkScanResult) →
  Nat →
    Nat →
      Array LakeportJson.TapeInternal.ChunkScanResult →
        Array LakeportJson.TapeInternal.ChunkScanResult
```

## Namespace `LakeportJson.TapeInternal.scanNumberEndBA`

<details>
<summary>Proofs / Theorems in `LakeportJson.TapeInternal.scanNumberEndBA` (1)</summary>

- **`LakeportJson.TapeInternal.scanNumberEndBA.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem LakeportJson.TapeInternal.scanNumberEndBA.congr_simp : ∀ (bs bs_1 : ByteArray) (e_bs : bs = bs_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (start start_1 : USize), start = start_1 → ∀ (hLim : lim.toNat ≤ bs.size), LakeportJson.TapeInternal.scanNumberEndBA bs lim start hLim = LakeportJson.TapeInternal.scanNumberEndBA bs_1 lim_1 start_1 ⋯
  ```

</details>

## Namespace `LakeportJson.TapeInternal.scanStrEndBA`

<details>
<summary>Proofs / Theorems in `LakeportJson.TapeInternal.scanStrEndBA` (1)</summary>

- **`LakeportJson.TapeInternal.scanStrEndBA.congr_simp`** (proof, `packages/lakeport-json/src/LakeportJson/Tape.lean:1`)
  ```lean
  theorem LakeportJson.TapeInternal.scanStrEndBA.congr_simp : ∀ (bs bs_1 : ByteArray) (e_bs : bs = bs_1) (lim lim_1 : USize) (e_lim : lim = lim_1) (fuel fuel_1 : USize), fuel = fuel_1 → ∀ (i i_1 : USize), i = i_1 → ∀ (hasEsc hasEsc_1 : Bool), hasEsc = hasEsc_1 → ∀ (hLim : lim.toNat ≤ bs.size), LakeportJson.TapeInternal.scanStrEndBA bs lim fuel i hasEsc hLim = LakeportJson.TapeInternal.scanStrEndBA bs_1 lim_1 fuel_1 i_1 hasEsc_1 ⋯
  ```

</details>

