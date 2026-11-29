# JSON parsing and codecs (`json-codec`)

Parse, build, and decode RFC 8259 JSON with `LakeportJson` using pure Lean `Init` types and zero `Float`s (bit-identical across `wasm32` and 64-bit native hosts).

## API

- `LakeportJson.Json` (`.null`, `.bool`, `.num`, `.str`, `.arr`, `.obj`)
- `LakeportJson.JsonNumber` (`mantissa : Int`, `exponent : Nat`, `fromNat`, `fromInt`, `normalize`, `toInt?`, `toNat?`, `toString`)
- `LakeportJson.JsonError` (`kind : JsonErrorKind`, `message`, `offset`, `line`, `col`)
- `LakeportJson.Json.parse`, `Json.parseBytes`, `Json.stringify`, `Json.toUTF8`
- `LakeportJson.Json.mkObj`, `Json.field`, `Json.field?`, `Json.fieldAs`, `Json.fieldOpt`, `Json.fieldD`, `Json.at?`, `Json.atIdx`, `Json.atAs`
- `LakeportJson.ToJson`, `LakeportJson.FromJson`, `LakeportJson.JsonCodec`, `LakeportJson.LawfulJsonCodec`
- `LakeportJson.toJson`, `fromJson`, `encodeJson`, `encodeJsonBytes`, `decodeJson`, `decodeJsonAs`, `decodeJsonBytes`, `decodeJsonBytesAs`

Built-in instances exist for `Unit`, `Bool`, `Nat`, `Int`, `UInt8`, `UInt16`, `UInt32`, `UInt64`, `String`, `Json`, `JsonNumber`, `Option α`, `List α`, `Array α`, `α × β`, and `Sum α β`.

## Minimal example

Checked by: `docs/cookbook/fixtures/src/JsonCodec.lean`

```lean
import LakeportJson
/-! Cookbook fixture for `docs/cookbook/json-codec.md`. -/
namespace Cookbook.JsonCodec
open LakeportJson

structure TaskItem where
  id : Nat
  title : String
  done : Bool := false
  note : Option String := none
  deriving DecidableEq, Repr, Inhabited

instance : ToJson TaskItem where
  toJson item := Json.mkObj [
    ("id", toJson item.id),
    ("title", toJson item.title),
    ("done", toJson item.done),
    ("note", toJson item.note)
  ]

instance : FromJson TaskItem where
  fromJson j := do
    let id ← j.fieldAs Nat "id"
    let title ← j.fieldAs String "title"
    let done ← j.fieldD Bool "done" false
    let note ← j.fieldOpt String "note"
    pure { id, title, done, note }

def sampleItem : TaskItem :=
  { id := 7, title := "Ship docs", done := true, note := some "verified" }

def sampleEncoded : String :=
  encodeJson sampleItem

def sampleDecoded : Except JsonError TaskItem :=
  decodeJson sampleEncoded

-- Working with exact base-10 `JsonNumber` (no `Float`)
def parsePriceCents (raw : String) : Except JsonError Int := do
  let j ← Json.parse raw
  let n ← fromJson (α := JsonNumber) j
  let norm := n.normalize
  if norm.exponent == 0 then pure (norm.mantissa * 100)
  else if norm.exponent == 1 then pure (norm.mantissa * 10)
  else if norm.exponent == 2 then pure norm.mantissa
  else throw (JsonError.mkCodec (.custom "more than 2 decimal places"))

#guard sampleDecoded == .ok sampleItem
#guard decodeJson (α := TaskItem) "{\"id\":1,\"title\":\"Minimal\"}" ==
  .ok { id := 1, title := "Minimal", done := false, note := none }
#guard parsePriceCents "12.50" == .ok 1250

end Cookbook.JsonCodec
```

## Units, limits, and edge cases

- `LakeportJson.Parser.defaultMaxDepth` is `1024` nested containers; deeper inputs fail with `.maxDepthExceeded`.
- `LakeportJson.maxScientificExponent` is `20000`; larger `e`/`E` exponents fail with `.numberOutOfRange`.
- Strict RFC 8259 parsing rejects trailing commas, trailing non-whitespace bytes, leading-zero numbers, lone UTF-16 surrogates, invalid UTF-8, and unescaped control characters (`< 0x20`).
- `Json.fieldOpt` treats both a missing key AND a `null` value as `.ok none`, while failing on wrong non-null types.
- `ToJson (Option α)` encodes `none` as `null` and wraps collisions (such as `some none` or `{"$some": ...}`) in `{"$some": ...}` so `Option` codecs remain injective.

## See also

- `lakeport docs http-json` (HTTP + `LakeportJson`)
- `lakeport docs kv-storage` (storing JSON strings in KV)
- `lakeport docs lean-string`
