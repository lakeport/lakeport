# `lakeport-xml` (`LakeportXml`)

High-throughput, pure-Lean 4 (`Init`-only) **XML 1.0 + Namespaces** parser, serializer, typed codec, incremental stream parser, and parallel zero-copy structural tape indexer for Lakeport (`native` & `wasm32`).

## Highlights

- **Pure Lean 4 `Init` Only**: Zero C FFI, zero external packages, `0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`, and `wasm32`-clean unboxed 64-bit integer operations.
- **XXE & Billion Laughs Immune by Construction**: Deterministic rejection of `<!DOCTYPE` and `<!ENTITY` (`XmlErrorKind.forbiddenDtd`) in both the lexical transition monoid and parser, with exact 1-based `line` and `column` diagnostics.
- **64-Bit SWAR + Parallel Monoid Indexing**:
  - 8-byte word-at-a-time SWAR delimiter scanning (`<`, `&`, `"`, `'`, `]`, `-`, `?`, `\r`, `\n`) and ASCII/UTF-8 validation.
  - Kernel-verified 22-state lexical transducer monoid (`XmlLexTrans`) and bicyclic tag-depth stack monoid (`TagStackSummary`), enabling data-parallel `Task.spawn` structural indexing (`XmlTape.index`) over multi-megabyte documents.
- **Zero-Copy `XmlTape` & $O(1)$ `XmlCursor` Navigation**: Packed 16-byte (`2 × UInt64`) tape records with precomputed subtree jump offsets so `cursor.nextSibling?` skips arbitrary subtrees in $O(1)$ time.
- **Non-Blocking Incremental `XmlStream`**: Monotonically advances `XmlLexState` across arbitrary network chunks without re-scanning previous bytes.
- **Kernel-Verified Laws (`LakeportXml.Laws`)**: Associativity & partition equivalence of `XmlLexTrans` and `TagStackSummary`, `unescapeXmlEntities (escapeXmlText s) = .ok s`, and `LawfulXmlCodec` (`fromXml (toXml x) = .ok x`) across `Bool`, `Nat`, `Int`, `UInt8..64`, `String`, `Option`, `List`, `Array`, `Prod`, `XmlNode`, and `XmlDocument`.

---

## Quick Start

### 1. Parse, Query & Serialize DOM (`XmlDocument` / `XmlNode`)

```lean
import LakeportXml
open LakeportXml

def exampleDom : Except XmlError String := do
  let raw :=
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<atom:feed xmlns:atom=\"http://www.w3.org/2005/Atom\" rev=\"7\">" ++
    "  <atom:entry id=\"e1\"><atom:title>Lean &amp; XML 🚀</atom:title></atom:entry>" ++
    "</atom:feed>"
  let doc ← Xml.parse raw
  let rev ← doc.attrAs Nat "rev"          -- 7
  let entry ← doc.child "entry"           -- matches `atom:entry` by qname or localName
  let title := (entry.child? "title").map (·.textContent) -- some "Lean & XML 🚀"
  let outDoc := Xml.doc
    (Xml.el "summary" #[("rev", toString rev)]
      #[Xml.el "headline" #[] #[Xml.txt (title.getD "")]])
  return Xml.pretty outDoc 2
```

### 2. Zero-Copy `XmlTape` & $O(1)$ `XmlCursor` Navigation

```lean
import LakeportXml
open LakeportXml

def scanTitles (utf8Bytes : ByteArray) : Except XmlError (Array String) := do
  -- Auto-dispatches single-threaded SWAR (< 64 KB) or parallel Task.spawn (≥ 64 KB)
  let tape ← XmlTape.index utf8Bytes
  let root := tape.rootCursor
  return root.elements.filterMap fun item =>
    (item.child? "title").map (·.textContent)
```

### 3. Incremental Non-Blocking `XmlStream` (HTTP / SSE / XMPP / RSS)

```lean
import LakeportXml
open LakeportXml

def consumeChunks (chunks : Array ByteArray) : Except XmlError (Array XmlNode) := do
  let mut stream := XmlStream.unbounded -- constant-memory mode for infinite feeds
  let mut items : Array XmlNode := #[]
  for chunk in chunks do
    let (s', ready) ← stream.pushBytes chunk
    stream := s'
    items := items ++ ready
  let _ ← stream.finish
  return items
```

### 4. Typed `ToXml` / `FromXml` / `LawfulXmlCodec`

```lean
import LakeportXml
open LakeportXml

def roundtripPayload : Except XmlError (Option (Array (String × Int))) :=
  let value : Option (Array (String × Int)) := some #[("delta", -42), ("ok & <safe>", 100)]
  let xmlStr := encodeXml value
  decodeXml xmlStr -- .ok (some #[("delta", -42), ("ok & <safe>", 100)])
```

---

## Module Layout

| Module | Responsibility |
|---|---|
| `LakeportXml.Types` | `XmlName`, `XmlAttr`, `XmlProlog`, `XmlNode`, `XmlDocument`, `XmlError`, builders & query helpers |
| `LakeportXml.Swar` | 64-bit `UInt64` word-at-a-time SWAR delimiter scanners & UTF-8 validator |
| `LakeportXml.Monoid` | 22-state `XmlLexTrans` monoid, `TagStackSummary` bicyclic monoid & parallel `Task.spawn` scan |
| `LakeportXml.Serializer` | SWAR + `ByteArray.copySlice` compact (`Xml.stringify`, `Xml.toUTF8`) & pretty (`Xml.pretty`) writers |
| `LakeportXml.Parser` | Iterative heap-stack XML 1.0 + Namespaces parser with strict DTD/XXE rejection |
| `LakeportXml.Tape` | Sequential & 2-pass parallel `XmlTape` structural indexer and $O(1)$ `XmlCursor` |
| `LakeportXml.Stream` | Non-blocking incremental `XmlStream` (`pushBytes`, `push`, `takeEvents`, `finish`) |
| `LakeportXml.Codec` | `ToXml`, `FromXml`, `ToXmlAttr`, `FromXmlAttr`, `XmlCodec`, `LawfulXmlCodec` |
| `LakeportXml.Laws` | Kernel-verified monoid, stack, entity-escape, codec round-trip & XXE rejection theorems |
