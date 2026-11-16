import LakeportXml.Parser
/-!
# `LakeportXml.Codec` — Typed `ToXml`, `FromXml`, `XmlCodec` & `LawfulXmlCodec` Typeclasses

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).
-/
namespace LakeportXml

/-- Encode a Lean value of type `α` into an `XmlNode`. -/
class ToXml (α : Type) where
  toXml : α → XmlNode

/-- Decode a Lean value of type `α` from an `XmlNode`. -/
class FromXml (α : Type) where
  fromXml : XmlNode → Except XmlError α

/-- Explicit first-class bidirectional XML codec value. -/
structure XmlCodec (α : Type) where
  encode : α → XmlNode
  decode : XmlNode → Except XmlError α

namespace XmlCodec

/-- Reify typeclass instances `[ToXml α]` and `[FromXml α]` into an `XmlCodec α`. -/
@[inline] def ofType (α : Type) [ToXml α] [FromXml α] : XmlCodec α :=
  { encode := ToXml.toXml, decode := FromXml.fromXml }

/-- Round-trip lawfulness predicate for an explicit `XmlCodec α`. -/
def Lawful {α : Type} (c : XmlCodec α) : Prop :=
  ∀ x : α, c.decode (c.encode x) = .ok x

end XmlCodec

/-- Typeclass asserting kernel-verified round-trip `fromXml (toXml x) = .ok x` for all `x : α`. -/
class LawfulXmlCodec (α : Type) [ToXml α] [FromXml α] : Prop where
  fromXml_toXml : ∀ x : α, FromXml.fromXml (ToXml.toXml x) = .ok x

/-! ## Top-Level Codec Entry Points -/

/-- Convert `x : α` into an `XmlNode`. -/
@[inline] def toXml {α : Type} [ToXml α] (x : α) : XmlNode :=
  ToXml.toXml x

/-- Decode `α` from an `XmlNode`. -/
@[inline] def fromXml {α : Type} [FromXml α] (node : XmlNode) : Except XmlError α :=
  FromXml.fromXml node

/-- Convert `x : α` into an attribute string. -/
@[inline] def toXmlAttr {α : Type} [ToXmlAttr α] (x : α) : String :=
  ToXmlAttr.toXmlAttr x

/-- Decode `α` from an attribute string. -/
@[inline] def fromXmlAttr {α : Type} [FromXmlAttr α] (s : String) : Except XmlError α :=
  FromXmlAttr.fromXmlAttr s

/-- Encode `x : α` to a standalone UTF-8 XML `ByteArray`. -/
def encodeXmlBytes {α : Type} [ToXml α] (x : α) (prolog : Option XmlProlog := none) : ByteArray :=
  Xml.toUTF8 { prolog, root := ToXml.toXml x }

/-- Decode `α` from a standalone UTF-8 XML `ByteArray`. -/
def decodeXmlBytes {α : Type} [FromXml α] (b : ByteArray) : Except XmlError α := do
  let doc ← Xml.parseBytes b
  FromXml.fromXml doc.root

/-- Encode `x : α` to a standalone XML 1.0 `String`. -/
def encodeXml {α : Type} [ToXml α] (x : α) (prolog : Option XmlProlog := none) : String :=
  Xml.stringify { prolog, root := ToXml.toXml x }

/-- Decode `α` from a standalone XML 1.0 `String`. -/
def decodeXml {α : Type} [FromXml α] (s : String) : Except XmlError α := do
  let doc ← Xml.parse s
  FromXml.fromXml doc.root

/-! ## Pure Structural Codec Helpers -/

/-- Concatenate `.text` / `.cdata` children of a scalar element without `ByteArray` round-trip. -/
def xmlExtractScalarList : List XmlNode → Option String
  | [] => some ""
  | [.text s] => some s
  | [.cdata s] => some s
  | .text s :: rest =>
    match xmlExtractScalarList rest with
    | some tail => some (s ++ tail)
    | none => none
  | .cdata s :: rest =>
    match xmlExtractScalarList rest with
    | some tail => some (s ++ tail)
    | none => none
  | .comment _ :: rest => xmlExtractScalarList rest
  | .element _ _ _ :: _ => none

@[inline] def xmlEncodeScalarElem (tag : String) (val : String) : XmlNode :=
  .element { prefix? := none, localName := tag } #[]
    (if val.isEmpty then #[] else #[.text val])

def xmlExpectScalarElem (expectedTag : String) (node : XmlNode) : Except XmlError String :=
  match node with
  | .element n _ cs =>
    if n.prefix? == none && n.localName == expectedTag then
      match xmlExtractScalarList cs.toList with
      | some s => .ok s
      | none => .error (XmlError.mkSimple .codecError s!"expected scalar text inside <{expectedTag}>")
    else
      .error (XmlError.mkSimple .codecError s!"expected <{expectedTag}>, got <{n.qname}>")
  | _ => .error (XmlError.mkSimple .codecError s!"expected <{expectedTag}> element")

/-- Decode a list of `XmlNode`s via `[FromXml α]`. -/
def xmlDecodeNodeList {α : Type} [FromXml α] : List XmlNode → Except XmlError (List α)
  | [] => .ok []
  | n :: ns => do
    let x ← FromXml.fromXml n
    let xs ← xmlDecodeNodeList ns
    return x :: xs

/-! ## Built-In `ToXml` & `FromXml` Instances -/

instance : ToXml XmlNode where
  toXml n := n

instance : FromXml XmlNode where
  fromXml n := .ok n

instance : ToXml Bool where
  toXml b := .element { localName := "bool" } #[] #[.text (if b then "true" else "false")]

instance : FromXml Bool where
  fromXml node := do
    let s ← xmlExpectScalarElem "bool" node
    match s with
    | "true" => .ok true
    | "false" => .ok false
    | _ => .error (XmlError.mkSimple .codecError s!"invalid <bool> content '{s}'")

instance : ToXml Nat where
  toXml n := .element { localName := "nat" } #[] #[.text (xmlFormatNat n)]

instance : FromXml Nat where
  fromXml node := do
    let s ← xmlExpectScalarElem "nat" node
    match xmlParseNat? s with
    | some n => .ok n
    | none => .error (XmlError.mkSimple .codecError s!"invalid <nat> content '{s}'")

instance : ToXml Int where
  toXml i := .element { localName := "int" } #[] #[.text (xmlFormatInt i)]

instance : FromXml Int where
  fromXml node := do
    let s ← xmlExpectScalarElem "int" node
    match xmlParseInt? s with
    | some i => .ok i
    | none => .error (XmlError.mkSimple .codecError s!"invalid <int> content '{s}'")

instance : ToXml UInt8 where
  toXml u := .element { localName := "uint8" } #[] #[.text (xmlFormatNat u.toNat)]

instance : FromXml UInt8 where
  fromXml node := do
    let s ← xmlExpectScalarElem "uint8" node
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt8.size then .ok (UInt8.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"<uint8> out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid <uint8> content '{s}'")

instance : ToXml UInt16 where
  toXml u := .element { localName := "uint16" } #[] #[.text (xmlFormatNat u.toNat)]

instance : FromXml UInt16 where
  fromXml node := do
    let s ← xmlExpectScalarElem "uint16" node
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt16.size then .ok (UInt16.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"<uint16> out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid <uint16> content '{s}'")

instance : ToXml UInt32 where
  toXml u := .element { localName := "uint32" } #[] #[.text (xmlFormatNat u.toNat)]

instance : FromXml UInt32 where
  fromXml node := do
    let s ← xmlExpectScalarElem "uint32" node
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt32.size then .ok (UInt32.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"<uint32> out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid <uint32> content '{s}'")

instance : ToXml UInt64 where
  toXml u := .element { localName := "uint64" } #[] #[.text (xmlFormatNat u.toNat)]

instance : FromXml UInt64 where
  fromXml node := do
    let s ← xmlExpectScalarElem "uint64" node
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt64.size then .ok (UInt64.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"<uint64> out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid <uint64> content '{s}'")

instance : ToXml String where
  toXml s := xmlEncodeScalarElem "string" s

instance : FromXml String where
  fromXml node := xmlExpectScalarElem "string" node

instance {α : Type} [ToXml α] : ToXml (Option α) where
  toXml
    | none =>
      .element { localName := "option" } #[{ name := { localName := "kind" }, value := "none" }] #[]
    | some v =>
      .element { localName := "option" } #[{ name := { localName := "kind" }, value := "some" }] #[ToXml.toXml v]

instance {α : Type} [FromXml α] : FromXml (Option α) where
  fromXml
    | .element n as cs =>
      if n.prefix? == none && n.localName == "option" then
        match as.toList, cs.toList with
        | [{ name := { prefix? := none, localName := "kind" }, value := "none" }], [] =>
          .ok none
        | [{ name := { prefix? := none, localName := "kind" }, value := "some" }], [child] => do
          let v ← FromXml.fromXml child
          return some v
        | _, _ =>
          .error (XmlError.mkSimple .codecError "malformed <option> attributes or children")
      else
        .error (XmlError.mkSimple .codecError s!"expected <option>, got <{n.qname}>")
    | _ => .error (XmlError.mkSimple .codecError "expected <option> element")

instance {α : Type} [ToXml α] : ToXml (List α) where
  toXml xs :=
    .element { localName := "list" } #[] (xs.map ToXml.toXml).toArray

instance {α : Type} [FromXml α] : FromXml (List α) where
  fromXml
    | .element n _ cs =>
      if n.prefix? == none && n.localName == "list" then
        xmlDecodeNodeList cs.toList
      else
        .error (XmlError.mkSimple .codecError s!"expected <list>, got <{n.qname}>")
    | _ => .error (XmlError.mkSimple .codecError "expected <list> element")

instance {α : Type} [ToXml α] : ToXml (Array α) where
  toXml xs :=
    .element { localName := "array" } #[] (xs.toList.map ToXml.toXml).toArray

instance {α : Type} [FromXml α] : FromXml (Array α) where
  fromXml
    | .element n _ cs =>
      if n.prefix? == none && n.localName == "array" then do
        let ls ← xmlDecodeNodeList cs.toList
        return ls.toArray
      else
        .error (XmlError.mkSimple .codecError s!"expected <array>, got <{n.qname}>")
    | _ => .error (XmlError.mkSimple .codecError "expected <array> element")

instance {α β : Type} [ToXml α] [ToXml β] : ToXml (α × β) where
  toXml p :=
    .element { localName := "pair" } #[] #[ToXml.toXml p.1, ToXml.toXml p.2]

instance {α β : Type} [FromXml α] [FromXml β] : FromXml (α × β) where
  fromXml
    | .element n _ cs =>
      if n.prefix? == none && n.localName == "pair" then
        match cs.toList with
        | [ca, cb] => do
          let a ← FromXml.fromXml ca
          let b ← FromXml.fromXml cb
          return (a, b)
        | _ => .error (XmlError.mkSimple .codecError "<pair> requires exactly 2 child elements")
      else
        .error (XmlError.mkSimple .codecError s!"expected <pair>, got <{n.qname}>")
    | _ => .error (XmlError.mkSimple .codecError "expected <pair> element")

instance : ToXml XmlDocument where
  toXml doc :=
    match doc.prolog with
    | none =>
      .element { localName := "document" }
        #[{ name := { localName := "prolog" }, value := "none" }]
        #[doc.root]
    | some p =>
      let encFlag := match p.encoding with | none => "none" | some _ => "some"
      let encVal := match p.encoding with | none => "" | some e => e
      let saVal := match p.standalone with | none => "none" | some true => "yes" | some false => "no"
      .element { localName := "document" }
        #[ { name := { localName := "prolog" }, value := "some" }
         , { name := { localName := "version" }, value := p.version }
         , { name := { localName := "encFlag" }, value := encFlag }
         , { name := { localName := "encoding" }, value := encVal }
         , { name := { localName := "standalone" }, value := saVal } ]
        #[doc.root]

instance : FromXml XmlDocument where
  fromXml
    | .element n as cs =>
      if n.prefix? == none && n.localName == "document" then
        match as.toList, cs.toList with
        | [{ name := { prefix? := none, localName := "prolog" }, value := "none" }], [root] =>
          .ok { prolog := none, root }
        | [ { name := { prefix? := none, localName := "prolog" }, value := "some" }
          , { name := { prefix? := none, localName := "version" }, value := ver }
          , { name := { prefix? := none, localName := "encFlag" }, value := encFlag }
          , { name := { prefix? := none, localName := "encoding" }, value := encVal }
          , { name := { prefix? := none, localName := "standalone" }, value := saVal } ], [root] =>
          let encRes : Except XmlError (Option String) :=
            match encFlag with
            | "none" => .ok none
            | "some" => .ok (some encVal)
            | _ => .error (XmlError.mkSimple .codecError "invalid document encFlag")
          let saRes : Except XmlError (Option Bool) :=
            match saVal with
            | "none" => .ok none
            | "yes" => .ok (some true)
            | "no" => .ok (some false)
            | _ => .error (XmlError.mkSimple .codecError "invalid document standalone flag")
          match encRes, saRes with
          | .ok enc?, .ok sa? => .ok { prolog := some { version := ver, encoding := enc?, standalone := sa? }, root }
          | .error e, _ => .error e
          | _, .error e => .error e
        | _, _ =>
          .error (XmlError.mkSimple .codecError "malformed <document> envelope")
      else
        .error (XmlError.mkSimple .codecError s!"expected <document>, got <{n.qname}>")
    | _ => .error (XmlError.mkSimple .codecError "expected <document> element")

end LakeportXml
