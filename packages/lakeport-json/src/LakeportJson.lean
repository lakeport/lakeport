import LakeportJson.Types
import LakeportJson.Swar
import LakeportJson.Monoid
import LakeportJson.Serializer
import LakeportJson.Parser
import LakeportJson.Tape
import LakeportJson.Stream
import LakeportJson.Codec
import LakeportJson.Laws
/-!
# `LakeportJson` — Verified, Parallel SWAR/Monoid RFC 8259 JSON SDK for Lakeport

Pure Lean 4.35 (`Init` only) JSON SDK providing:
- Lossless `JsonNumber` (`mantissa : Int`, `exponent : Nat`) with zero `Float`s (`wasm32` & native bit-identical)
- High-throughput SWAR `ByteArray` serializer & pretty-printer (`Json.stringify`, `Json.pretty`, `Json.toUTF8`)
- Iterative stack-safe RFC 8259 parser (`Json.parse`, `Json.parseBytes`) with full `\uXXXX` & UTF-16 surrogate pairs
- Parallel `Task.spawn` 2-pass lexical monoid + bicyclic stack structural indexer (`JsonTape`, `JsonCursor`, `Json.parseParallel`)
- Non-blocking incremental `JsonStream`, cooperative `JsonChunkParser`, and parallel NDJSON `Json.parseLinesParallel`
- `ToJson`, `FromJson`, `JsonCodec`, `LawfulJsonCodec`, and kernel-verified monoid/codec/round-trip laws
-/
