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
