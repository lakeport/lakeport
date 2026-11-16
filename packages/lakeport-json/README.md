# `lakeport-json` (`LakeportJson`)

Verified, parallel SWAR/monoid RFC 8259 JSON SDK for **Lakeport**, written in **100% pure Lean 4.35 (`Init` only)** with:

- **Zero `sorry`, zero `axiom`, zero `unsafe`, zero `partial`, zero `Float`** across `src/`.
- **Bit-identical `wasm32` & native 64-bit semantics** via lossless base-10 `JsonNumber` (`mantissa : Int`, `exponent : Nat`) and shift-synthesized 64-bit SWAR masks (`broadcastByte`).
- **64-bit SWAR fast paths** for 8-byte safe-string run scanning, ASCII whitespace skipping, and strict RFC 3629 UTF-8 validation.
- **2-Pass Parallel `Task.spawn` Structural Indexer (`JsonTape` / `JsonCursor`)** backed by a kernel-verified 3-state lexical transition monoid (`LexTrans`) and bicyclic bracket stack monoid (`StackSummary`), with `O(1)` subtree skipping.
- **Non-blocking Incremental Streaming (`JsonStream`, `JsonChunkParser`) & Parallel NDJSON (`Json.parseLinesParallel`)**.
- **Bidirectional Codecs (`ToJson`, `FromJson`, `JsonCodec`) & Kernel-Verified `LawfulJsonCodec` Instances**.

---

## Module Layout

| Module | Description |
| --- | --- |
| `LakeportJson` | Umbrella import re-exporting the entire SDK |
| `LakeportJson.Types` | `Json`, `JsonNumber`, `JsonError`, `JsonErrorKind`, number scanner/parser, `field?`/`at?` |
| `LakeportJson.Swar` | 64-bit SWAR word loaders, `scanSafeStringRun`, `skipWhitespace`, RFC 3629 `validateUtf8` |
| `LakeportJson.Monoid` | `LexState`, `LexTrans`, `StackSummary`, and parallel chunk prefix resolver `resolveChunksParallel` |
| `LakeportJson.Serializer` | SWAR bulk-copy `Json.toUTF8`, `Json.stringify` (`compress`/`render`), and `Json.pretty` |
| `LakeportJson.Parser` | Iterative stack-safe RFC 8259 `Json.parse` / `Json.parseBytes` with full `\uXXXX` & UTF-16 surrogate pairs |
| `LakeportJson.Tape` | Parallel/sequential `JsonTape.index`, zero-copy `JsonCursor`, `Json.parseParallel`, `Json.parseAuto` |
| `LakeportJson.Stream` | Non-blocking `JsonStream` (NDJSON / HTTP chunks / SSE), `JsonChunkParser`, `Json.parseLinesParallel` |
| `LakeportJson.Codec` | `ToJson`, `FromJson`, `JsonCodec`, `LawfulJsonCodec`, `fieldAs`, `fieldOpt`, `fieldD` |
| `LakeportJson.Laws` | Kernel-proved monoid laws, universal `parseJsonNumber_toString`, `LawfulJsonCodec` proofs & parity theorems |

---

## Quick Start

### 1. Parsing, Serializing & Pretty-Printing

```lean
import LakeportJson

open LakeportJson

def exampleParseAndRender : Except JsonError String := do
  let doc ← Json.parse "{\"service\":\"lakeport\",\"port\":8080,\"unicode\":\"\\uD83D\\uDE80\"}"
  let svc ← doc.fieldAs String "service"
  let port ← doc.fieldAs Nat "port"
  let retries ← doc.fieldD Nat "retries" 3
  let response := Json.mkObj [
    ("service", toJson svc),
    ("port", toJson port),
    ("retries", toJson retries),
    ("rocket", doc.field? "unicode" |>.getD .null)
  ]
  return response.pretty 2
```

### 2. Typed Codecs & `LawfulJsonCodec`

```lean
import LakeportJson

open LakeportJson

structure Endpoint where
  host : String
  port : UInt16
  tls  : Option Bool
  deriving DecidableEq, Repr

instance : ToJson Endpoint where
  toJson e := Json.mkObj [
    ("host", toJson e.host),
    ("port", toJson e.port),
    ("tls",  toJson e.tls)
  ]

instance : FromJson Endpoint where
  fromJson j := do
    let host ← j.fieldAs String "host"
    let port ← j.fieldAs UInt16 "port"
    let tls  ← j.fieldAs (Option Bool) "tls"
    return { host, port, tls }

def roundTripEndpoint (ep : Endpoint) : Except JsonError Endpoint :=
  decodeJson (encodeJson ep)
```

Built-in `LawfulJsonCodec` instances (`∀ x, fromJson (toJson x) = .ok x`) are kernel-proved for `Unit`, `Bool`, `Nat`, `Int`, `UInt8`, `UInt16`, `UInt32`, `UInt64`, `String`, `Json`, `JsonNumber`, `Option α`, `List α`, `Array α`, `α × β`, and `Sum α β`.

### 3. Zero-Copy `JsonTape` & `JsonCursor` (`O(1)` Subtree Skipping)

For large payloads (`≥ 64 KB`), `JsonTape.index` automatically dispatches a 2-pass `Task.spawn` parallel monoid/SWAR indexer. `JsonCursor` traverses fields and array indices without allocating intermediate `Json` nodes:

```lean
import LakeportJson

open LakeportJson

def extractNestedToken (payload : ByteArray) : Except JsonError (Option String) := do
  let tape ← JsonTape.index payload
  let cursor := tape.root
  return do
    let metaCur ← cursor.field? "metadata"
    let tagsCur ← metaCur.field? "tags"
    let firstTag ← tagsCur.at? 0
    firstTag.asString?
```

### 4. Non-Blocking Streaming (`JsonStream`) & Parallel NDJSON

```lean
import LakeportJson

open LakeportJson

def streamChunks (chunks : List ByteArray) : Except JsonError (Array Json) := do
  let mut stream := JsonStream.empty
  let mut acc : Array Json := #[]
  for chunk in chunks do
    let (stream', ready) ← stream.pushBytes chunk
    stream := stream'
    acc := acc ++ ready
  let tail ← stream.finish
  return acc ++ tail

def parseJsonLinesBatch (ndjsonBytes : ByteArray) : Except JsonError (Array Json) :=
  Json.parseLinesParallel ndjsonBytes
```

---

## Verified Algebraic & Round-Trip Guarantees (`LakeportJson.Laws`)

- **Lexical Transition Monoid**: `LexTrans.comp_assoc`, `LexTrans.id_comp`, `LexTrans.comp_id`, `lexSummarizeList_append`, `lexSummarizeList_eval`, and `lexSummarizeChunks_eq_flatten` (proving arbitrary parallel chunking produces the identical lexical state table as sequential scanning).
- **Bicyclic Bracket Stack Monoid**: `StackSummary.combine_assoc`, `StackSummary.empty_combine`, `StackSummary.combine_empty`, `stackSummarizeList_append`, and `stackSummarizeChunks_eq_flatten`.
- **Universal Number Round-Trip**: `parseJsonNumber_toString : ∀ n : JsonNumber, parseJsonNumber n.toString = .ok n`.
- **Codec Bijection Laws**: `LawfulJsonCodec.fromJson_toJson` for all 16 primitive and composite codecs, including nested `Option (Option α)` and `Option Unit`.
- **Concrete Kernel-Checked Parity & RFC 8259 Rejection Theorems**: `roundtrip_verifiedSampleJson`, `surrogate_pair_rocket_verified`, `parallel_5byte_eq_sequential`, `reject_lone_high_surrogate`, `reject_lone_low_surrogate`, `reject_unescaped_control_char`, `reject_trailing_comma`, `reject_leading_zero`, and `reject_trailing_bytes`.
