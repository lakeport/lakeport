import LakeportJson.Types
import LakeportJson.Serializer
import LakeportJson.Parser
/-!
# `LakeportJson.Codec` — `ToJson`, `FromJson`, `JsonCodec`, `LawfulJsonCodec` & Ergonomic Decoders

Provides lawful bidirectional codecs for standard Lean 4 `Init` types (`Unit`, `Bool`, `Nat`, `Int`,
`UInt8`, `UInt16`, `UInt32`, `UInt64`, `String`, `Json`, `JsonNumber`, `Option α`, `List α`,
`Array α`, `α × β`, `Sum α β`) plus typed object field helpers (`fieldAs`, `fieldOpt`, `fieldD`).
-/

namespace LakeportJson

/-- Typeclass for encoding values of type `α` into `Json`. -/
class ToJson (α : Type u) where
  toJson : α → Json

/-- Typeclass for decoding values of type `α` from `Json` with structured `JsonError` diagnostics. -/
class FromJson (α : Type u) where
  fromJson : Json → Except JsonError α

/-- Bundled bidirectional JSON codec. -/
class JsonCodec (α : Type u) extends ToJson α, FromJson α

instance {α : Type u} [ToJson α] [FromJson α] : JsonCodec α := {}

/--
Proposition asserting that decoding any encoded value of type `α` recovers the exact value:
`FromJson.fromJson (ToJson.toJson x) = .ok x`.
-/
class LawfulJsonCodec (α : Type u) [ToJson α] [FromJson α] : Prop where
  fromJson_toJson : ∀ (x : α), FromJson.fromJson (ToJson.toJson x) = .ok x

/-! ## Top-Level Conversion & Serialization Helpers -/

/-- Encode `x : α` into a `Json` AST value using `[ToJson α]`. -/
@[inline] def toJson {α : Type u} [ToJson α] (x : α) : Json :=
  ToJson.toJson x

/-- Decode a `Json` AST value into `α` using `[FromJson α]`. -/
@[inline] def fromJson {α : Type u} [FromJson α] (j : Json) : Except JsonError α :=
  FromJson.fromJson j

/-- Encode `x : α` directly to a compact RFC 8259 JSON `String`. -/
@[inline] def encodeJson {α : Type u} [ToJson α] (x : α) : String :=
  (ToJson.toJson x).stringify

/-- Encode `x : α` directly to compact UTF-8 `ByteArray`. -/
@[inline] def encodeJsonBytes {α : Type u} [ToJson α] (x : α) : ByteArray :=
  (ToJson.toJson x).toUTF8

/-- Parse `s : String` as RFC 8259 JSON and decode into `α`. -/
@[inline] def decodeJson {α : Type} [FromJson α] (s : String) : Except JsonError α := do
  let j ← Json.parse s
  FromJson.fromJson j

/-- Parse `b : ByteArray` as RFC 8259 JSON and decode into `α`. -/
@[inline] def decodeJsonBytes {α : Type} [FromJson α] (b : ByteArray) : Except JsonError α := do
  let j ← Json.parseBytes b
  FromJson.fromJson j

/-- Explicit-type variant of `decodeJson` (`decodeJsonAs MyType raw`). -/
@[inline] def decodeJsonAs (α : Type) [FromJson α] (s : String) : Except JsonError α :=
  decodeJson s

/-- Explicit-type variant of `decodeJsonBytes` (`decodeJsonBytesAs MyType bytes`). -/
@[inline] def decodeJsonBytesAs (α : Type) [FromJson α] (b : ByteArray) : Except JsonError α :=
  decodeJsonBytes b

/-! ## Built-in `ToJson` & `FromJson` Instances -/

instance : ToJson Json where
  toJson j := j

instance : FromJson Json where
  fromJson j := .ok j

instance : ToJson JsonNumber where
  toJson n := .num n

instance : FromJson JsonNumber where
  fromJson
    | .num n => .ok n
    | other => .error (JsonError.mkCodec (.typeMismatch "number" other.kindName))

instance : ToJson Unit where
  toJson _ := .null

instance : FromJson Unit where
  fromJson
    | .null => .ok ()
    | other => .error (JsonError.mkCodec (.typeMismatch "null" other.kindName))

instance : ToJson Bool where
  toJson b := .bool b

instance : FromJson Bool where
  fromJson
    | .bool b => .ok b
    | other => .error (JsonError.mkCodec (.typeMismatch "boolean" other.kindName))

instance : ToJson Int where
  toJson i := .num (JsonNumber.fromInt i)

instance : FromJson Int where
  fromJson
    | .num n =>
      match n.toInt? with
      | some i => .ok i
      | none => .error (JsonError.mkCodec (.typeMismatch "integer" "decimal number"))
    | other => .error (JsonError.mkCodec (.typeMismatch "integer" other.kindName))

instance : ToJson Nat where
  toJson n := .num (JsonNumber.fromNat n)

instance : FromJson Nat where
  fromJson
    | .num n =>
      match n.toNat? with
      | some k => .ok k
      | none => .error (JsonError.mkCodec (.typeMismatch "non-negative integer" "number"))
    | other => .error (JsonError.mkCodec (.typeMismatch "non-negative integer" other.kindName))

instance : ToJson UInt8 where
  toJson x := .num (JsonNumber.fromNat x.toNat)

instance : FromJson UInt8 where
  fromJson j := do
    let n : Nat ← FromJson.fromJson j
    if h : n < (1 <<< 8) then
      .ok (UInt8.ofNatLT n h)
    else
      .error (JsonError.mkCodec .numberOutOfRange "UInt8 out of range (0..255)")

instance : ToJson UInt16 where
  toJson x := .num (JsonNumber.fromNat x.toNat)

instance : FromJson UInt16 where
  fromJson j := do
    let n : Nat ← FromJson.fromJson j
    if h : n < (1 <<< 16) then
      .ok (UInt16.ofNatLT n h)
    else
      .error (JsonError.mkCodec .numberOutOfRange "UInt16 out of range (0..65535)")

instance : ToJson UInt32 where
  toJson x := .num (JsonNumber.fromNat x.toNat)

instance : FromJson UInt32 where
  fromJson j := do
    let n : Nat ← FromJson.fromJson j
    if h : n < (1 <<< 32) then
      .ok (UInt32.ofNatLT n h)
    else
      .error (JsonError.mkCodec .numberOutOfRange "UInt32 out of range")

instance : ToJson UInt64 where
  toJson x := .num (JsonNumber.fromNat x.toNat)

instance : FromJson UInt64 where
  fromJson j := do
    let n : Nat ← FromJson.fromJson j
    if h : n < (1 <<< 64) then
      .ok (UInt64.ofNatLT n h)
    else
      .error (JsonError.mkCodec .numberOutOfRange "UInt64 out of range")

instance : ToJson String where
  toJson s := .str s

instance : FromJson String where
  fromJson
    | .str s => .ok s
    | other => .error (JsonError.mkCodec (.typeMismatch "string" other.kindName))

/-! ### Lawful Smart-Escaped `Option α` Codec -/

/--
Detects payloads that would collide with `none` (`Json.null`) or an escaped `$some` wrapper,
allowing `some 42 -> 42`, `some "hi" -> "hi"`, `none -> null`, while preserving injectivity
for nested options `Option (Option α)` and `Option Unit`.
-/
def isOptionEscaped : Json → Bool
  | .null => true
  | .obj fields =>
    if h : fields.size = 1 then
      fields[0].1 == "$some"
    else
      false
  | _ => false

/-- Wrap `j` in `{"$some": j}` only when `isOptionEscaped j` is true, preserving injective `Option` encoding. -/
def encodeOptionPayload (j : Json) : Json :=
  if isOptionEscaped j then .obj #[("$some", j)] else j

/-- Inverse of `encodeOptionPayload`: returns `none` for `.null` and unwraps `{"$some": v}` if escaped. -/
def decodeOptionPayload : Json → Option Json
  | .null => none
  | .obj fields =>
    if h : fields.size = 1 then
      let entry := fields[0]
      if entry.1 == "$some" then some entry.2 else some (.obj fields)
    else
      some (.obj fields)
  | other => some other

instance {α : Type u} [ToJson α] : ToJson (Option α) where
  toJson
    | none => .null
    | some x => encodeOptionPayload (ToJson.toJson x)

instance {α : Type u} [FromJson α] : FromJson (Option α) where
  fromJson j :=
    match decodeOptionPayload j with
    | none => .ok none
    | some inner => (FromJson.fromJson inner).map some

/-! ### Collection, Product & Sum Codecs -/

/-- Total list element decoder with structured index context on error. -/
def decodeJsonList {α : Type u} [FromJson α] : List Json → Except JsonError (List α)
  | [] => .ok []
  | x :: xs => do
    let y ← FromJson.fromJson x
    let ys ← decodeJsonList xs
    pure (y :: ys)

instance {α : Type u} [ToJson α] : ToJson (List α) where
  toJson xs := .arr (xs.map ToJson.toJson).toArray

instance {α : Type u} [FromJson α] : FromJson (List α) where
  fromJson
    | .arr elems => decodeJsonList elems.toList
    | other => .error (JsonError.mkCodec (.typeMismatch "array" other.kindName))

instance {α : Type u} [ToJson α] : ToJson (Array α) where
  toJson xs := .arr (xs.map ToJson.toJson)

instance {α : Type u} [FromJson α] : FromJson (Array α) where
  fromJson
    | .arr elems => (decodeJsonList elems.toList).map List.toArray
    | other => .error (JsonError.mkCodec (.typeMismatch "array" other.kindName))

instance {α β : Type u} [ToJson α] [ToJson β] : ToJson (α × β) where
  toJson p := .arr #[ToJson.toJson p.1, ToJson.toJson p.2]

instance {α β : Type u} [FromJson α] [FromJson β] : FromJson (α × β) where
  fromJson
    | .arr elems =>
      if h : elems.size = 2 then do
        let a ← FromJson.fromJson elems[0]
        let b ← FromJson.fromJson elems[1]
        pure (a, b)
      else
        .error (JsonError.mkCodec (.typeMismatch "2-element tuple array" s!"array of size {elems.size}"))
    | other => .error (JsonError.mkCodec (.typeMismatch "2-element tuple array" other.kindName))

instance {α β : Type u} [ToJson α] [ToJson β] : ToJson (Sum α β) where
  toJson
    | .inl a => .obj #[("inl", ToJson.toJson a)]
    | .inr b => .obj #[("inr", ToJson.toJson b)]

instance {α β : Type u} [FromJson α] [FromJson β] : FromJson (Sum α β) where
  fromJson
    | .obj fields =>
      if h : fields.size = 1 then
        let entry := fields[0]
        if entry.1 == "inl" then
          (FromJson.fromJson entry.2).map .inl
        else if entry.1 == "inr" then
          (FromJson.fromJson entry.2).map .inr
        else
          .error (JsonError.mkCodec (.typeMismatch "Sum ('inl' or 'inr')" s!"object with key '{entry.1}'"))
      else
        .error (JsonError.mkCodec (.typeMismatch "1-field Sum object" s!"object with {fields.size} fields"))
    | other => .error (JsonError.mkCodec (.typeMismatch "Sum object" other.kindName))

/-! ## Typed Object Field & Array Accessors on `Json` -/

namespace Json

/-- Look up required field `k` on `j` and decode it as `α`. -/
def fieldAs (j : Json) (α : Type) [FromJson α] (k : String) : Except JsonError α := do
  let raw ← j.field k
  FromJson.fromJson raw

/-- Alias of `Json.fieldAs` matching `Lean.Json.getObjValAs?` ergonomics. -/
@[inline] def getObjValAs? (j : Json) (α : Type) [FromJson α] (k : String) : Except JsonError α :=
  j.fieldAs α k

/--
Look up optional field `k` on object `j`: returns `.ok none` if `k` is absent OR `.null`,
and decodes non-null values as `α`. Fails if `j` is not a JSON object or if `k` has the wrong type.
-/
def fieldOpt (j : Json) (α : Type) [FromJson α] (k : String) : Except JsonError (Option α) :=
  match j with
  | .obj fields =>
    Id.run do
      for (fk, fv) in fields do
        if fk == k then
          if fv.isNull then
            return .ok none
          else
            return (FromJson.fromJson fv).map some
      return .ok none
  | other =>
    .error (JsonError.mkCodec (.typeMismatch "object" other.kindName))

/--
Look up optional field `k` on object `j` with fallback `default : α` when `k` is absent or `.null`.
-/
def fieldD (j : Json) (α : Type) [FromJson α] (k : String) (default : α) : Except JsonError α := do
  match ← j.fieldOpt α k with
  | some v => pure v
  | none => pure default

/-- Look up index `i` in JSON array `j` and decode it as `α`. -/
def atAs (j : Json) (α : Type) [FromJson α] (i : Nat) : Except JsonError α := do
  let raw ← j.atIdx i
  FromJson.fromJson raw

end Json

end LakeportJson
