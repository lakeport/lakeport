import LakeportXml.Swar
/-!
# `LakeportXml.Serializer` — High-Throughput SWAR + `ByteArray.copySlice` XML 1.0 Serializer

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).
-/
namespace LakeportXml

/-! ## Pure Specification Text Escaper (Paired with `unescapeXmlEntities` in `Laws.lean`) -/

/-- Escape `&`, `<`, `>`, `"`, `'` on a `List Char`. -/
def escapeXmlChars : List Char → List Char
  | [] => []
  | '&' :: cs => '&' :: 'a' :: 'm' :: 'p' :: ';' :: escapeXmlChars cs
  | '<' :: cs => '&' :: 'l' :: 't' :: ';' :: escapeXmlChars cs
  | '>' :: cs => '&' :: 'g' :: 't' :: ';' :: escapeXmlChars cs
  | '"' :: cs => '&' :: 'q' :: 'u' :: 'o' :: 't' :: ';' :: escapeXmlChars cs
  | '\'' :: cs => '&' :: 'a' :: 'p' :: 'o' :: 's' :: ';' :: escapeXmlChars cs
  | c :: cs => c :: escapeXmlChars cs

/-- Escape all 5 XML predefined entities in `s`. -/
def escapeXmlText (s : String) : String :=
  String.ofList (escapeXmlChars s.toList)

/-! ## Static UTF-8 Byte Fragments (Allocated Once at Module Init) -/

namespace Serializer

private def bAmp      : ByteArray := "&amp;".toUTF8
private def bLt       : ByteArray := "&lt;".toUTF8
private def bGt       : ByteArray := "&gt;".toUTF8
private def bQuot     : ByteArray := "&quot;".toUTF8
private def bTabRef   : ByteArray := "&#9;".toUTF8
private def bLfRef    : ByteArray := "&#10;".toUTF8
private def bCrRef    : ByteArray := "&#13;".toUTF8
private def bCdataOp  : ByteArray := "<![CDATA[".toUTF8
private def bCdataCl  : ByteArray := "]]>".toUTF8
private def bCdataSpl : ByteArray := "]]]]><![CDATA[>".toUTF8
private def bCommOp   : ByteArray := "<!--".toUTF8
private def bCommCl   : ByteArray := "-->".toUTF8
private def bCloseOp  : ByteArray := "</".toUTF8
private def bSelfCl   : ByteArray := "/>".toUTF8
private def bEqQuot   : ByteArray := "=\"".toUTF8
private def bPrologOp : ByteArray := "<?xml version=\"".toUTF8
private def bEncAttr  : ByteArray := "\" encoding=\"".toUTF8
private def bSaYes    : ByteArray := "\" standalone=\"yes\"".toUTF8
private def bSaNo     : ByteArray := "\" standalone=\"no\"".toUTF8
private def bPiCl     : ByteArray := "?>".toUTF8
private def bSpaces64 : ByteArray := ("                                                                ").toUTF8

@[inline] def appendBytes (dst : ByteArray) (src : ByteArray) : ByteArray :=
  ByteArray.copySlice src 0 dst dst.size src.size false

@[inline] def appendSlice (dst : ByteArray) (src : ByteArray) (off len : Nat) : ByteArray :=
  if len == 0 then dst
  else ByteArray.copySlice src off dst dst.size len false

@[inline] def appendByte (dst : ByteArray) (b : UInt8) : ByteArray :=
  dst.push b

private def appendSpacesLoop : Nat → ByteArray → Nat → ByteArray
  | 0, dst, _ => dst
  | fuel + 1, dst, n =>
    if n == 0 then
      dst
    else if n ≤ 64 then
      ByteArray.copySlice bSpaces64 0 dst dst.size n false
    else
      let dst := ByteArray.copySlice bSpaces64 0 dst dst.size 64 false
      appendSpacesLoop fuel dst (n - 64)

@[inline] private def appendSpaces (dst : ByteArray) (n : Nat) : ByteArray :=
  appendSpacesLoop (n / 64 + 1) dst n

private def writeEscapedTextLoop : Nat → ByteArray → Nat → ByteArray → ByteArray
  | 0, _, _, dst => dst
  | fuel + 1, src, pos, dst =>
    if pos < src.size then
      let hit := Swar.scanSerializeTextSwar src pos src.size
      let runLen := if hit ≥ pos then hit - pos else 0
      let dst := appendSlice dst src pos runLen
      if hhit : hit < src.size then
        if hit ≥ pos then
          let c := src[hit]
          let esc :=
            if c == 0x3C then bLt
            else if c == 0x3E then bGt
            else if c == 0x26 then bAmp
            else bCrRef
          let dst := appendBytes dst esc
          writeEscapedTextLoop fuel src (hit + 1) dst
        else
          writeEscapedTextLoop fuel src (pos + 1) dst
      else
        dst
    else
      dst

/-- Append `s` to `dst` escaping `<`, `>`, `&`, and `\r` via 8-byte SWAR scan + bulk `copySlice`. -/
@[inline] def writeEscapedText (dst : ByteArray) (s : String) : ByteArray :=
  let src := s.toUTF8
  writeEscapedTextLoop src.size src 0 dst

private def writeEscapedAttrLoop : Nat → ByteArray → Nat → ByteArray → ByteArray
  | 0, _, _, dst => dst
  | fuel + 1, src, pos, dst =>
    if pos < src.size then
      let hit := Swar.scanSerializeAttrSwar src pos src.size
      let runLen := if hit ≥ pos then hit - pos else 0
      let dst := appendSlice dst src pos runLen
      if hhit : hit < src.size then
        if hit ≥ pos then
          let c := src[hit]
          let dst :=
            if c == 0x22 then appendBytes dst bQuot
            else if c == 0x3C then appendBytes dst bLt
            else if c == 0x3E then appendBytes dst bGt
            else if c == 0x26 then appendBytes dst bAmp
            else if c == 0x09 then appendBytes dst bTabRef
            else if c == 0x0A then appendBytes dst bLfRef
            else if c == 0x0D then appendBytes dst bCrRef
            else appendByte dst c
          writeEscapedAttrLoop fuel src (hit + 1) dst
        else
          writeEscapedAttrLoop fuel src (pos + 1) dst
      else
        dst
    else
      dst

/-- Append attribute value `s` to `dst` escaping `"`, `<`, `>`, `&`, `\t`, `\n`, `\r` via SWAR. -/
@[inline] def writeEscapedAttr (dst : ByteArray) (s : String) : ByteArray :=
  let src := s.toUTF8
  writeEscapedAttrLoop src.size src 0 dst

@[inline] def writeName (dst : ByteArray) (n : XmlName) : ByteArray :=
  match n.prefix? with
  | none => appendBytes dst n.localName.toUTF8
  | some p =>
    let dst := appendBytes dst p.toUTF8
    let dst := appendByte dst 0x3A
    appendBytes dst n.localName.toUTF8

private def writeAttrs (dst : ByteArray) (as : Array XmlAttr) : ByteArray :=
  Id.run do
    let mut buf := dst
    for a in as do
      buf := appendByte buf 0x20
      buf := writeName buf a.name
      buf := appendBytes buf bEqQuot
      buf := writeEscapedAttr buf a.value
      buf := appendByte buf 0x22
    return buf

private def writeCdataBodyLoop : Nat → ByteArray → Nat → ByteArray → ByteArray
  | 0, _, _, dst => dst
  | fuel + 1, src, pos, dst =>
    if pos < src.size then
      let hit := Swar.scanByteSwar src pos src.size 0x5D -- ']'
      if hit < src.size then
        if hit ≥ pos then
          if hit + 2 < src.size && (byteAt src (hit + 1)) == 0x5D && (byteAt src (hit + 2)) == 0x3E then
            let dst := appendSlice dst src pos (hit - pos)
            let dst := appendBytes dst bCdataSpl
            writeCdataBodyLoop fuel src (hit + 3) dst
          else
            let dst := appendSlice dst src pos (hit - pos + 1)
            writeCdataBodyLoop fuel src (hit + 1) dst
        else
          writeCdataBodyLoop fuel src (pos + 1) dst
      else
        appendSlice dst src pos (src.size - pos)
    else
      dst

def writeProlog (dst : ByteArray) (p : XmlProlog) : ByteArray :=
  let dst := appendBytes dst bPrologOp
  let dst := writeEscapedAttr dst p.version
  let dst :=
    match p.encoding with
    | none => dst
    | some enc =>
      let d := appendBytes dst bEncAttr
      writeEscapedAttr d enc
  let dst :=
    match p.standalone with
    | none => appendByte dst 0x22
    | some true => appendBytes dst bSaYes
    | some false => appendBytes dst bSaNo
  appendBytes dst bPiCl

mutual
/-- Compact single-pass `ByteArray` serializer for `XmlNode`. -/
def writeNodeCompact : XmlNode → ByteArray → ByteArray
  | .text s, dst =>
    writeEscapedText dst s
  | .cdata s, dst =>
    let src := s.toUTF8
    let dst := appendBytes dst bCdataOp
    let dst := writeCdataBodyLoop src.size src 0 dst
    appendBytes dst bCdataCl
  | .comment s, dst =>
    let dst := appendBytes dst bCommOp
    let dst := appendBytes dst s.toUTF8
    appendBytes dst bCommCl
  | .element name as cs, dst =>
    let dst := appendByte dst 0x3C
    let dst := writeName dst name
    let dst := writeAttrs dst as
    if cs.size == 0 then
      appendBytes dst bSelfCl
    else
      let dst := appendByte dst 0x3E
      let dst := writeNodeCompactList cs.toList dst
      let dst := appendBytes dst bCloseOp
      let dst := writeName dst name
      appendByte dst 0x3E

def writeNodeCompactList : List XmlNode → ByteArray → ByteArray
  | [], dst => dst
  | c :: rest, dst =>
    let dst := writeNodeCompact c dst
    writeNodeCompactList rest dst
end

private def isSingleInlineText (cs : Array XmlNode) : Option String :=
  if cs.size == 1 then
    match (cs.getD (0) default) with
    | .text s => some s
    | _ => none
  else
    none

mutual
/-- Pretty-printing `ByteArray` serializer for `XmlNode`. -/
def writeNodePretty : XmlNode → Nat → Nat → ByteArray → ByteArray
  | .text s, indent, depth, dst =>
    let dst := appendSpaces dst (depth * indent)
    writeEscapedText dst s
  | .cdata s, indent, depth, dst =>
    let dst := appendSpaces dst (depth * indent)
    let src := s.toUTF8
    let dst := appendBytes dst bCdataOp
    let dst := writeCdataBodyLoop src.size src 0 dst
    appendBytes dst bCdataCl
  | .comment s, indent, depth, dst =>
    let dst := appendSpaces dst (depth * indent)
    let dst := appendBytes dst bCommOp
    let dst := appendBytes dst s.toUTF8
    appendBytes dst bCommCl
  | .element name as cs, indent, depth, dst =>
    let dst := appendSpaces dst (depth * indent)
    let dst := appendByte dst 0x3C
    let dst := writeName dst name
    let dst := writeAttrs dst as
    if cs.size == 0 then
      appendBytes dst bSelfCl
    else
      match isSingleInlineText cs with
      | some txt =>
        let dst := appendByte dst 0x3E
        let dst := writeEscapedText dst txt
        let dst := appendBytes dst bCloseOp
        let dst := writeName dst name
        appendByte dst 0x3E
      | none =>
        let dst := appendByte dst 0x3E
        let dst := appendByte dst 0x0A
        let dst := writeNodePrettyList cs.toList indent (depth + 1) dst
        let dst := appendSpaces dst (depth * indent)
        let dst := appendBytes dst bCloseOp
        let dst := writeName dst name
        appendByte dst 0x3E

def writeNodePrettyList : List XmlNode → Nat → Nat → ByteArray → ByteArray
  | [], _, _, dst => dst
  | c :: rest, indent, depth, dst =>
    let dst := writeNodePretty c indent depth dst
    let dst := appendByte dst 0x0A
    writeNodePrettyList rest indent depth dst
end

end Serializer

namespace Xml

/-- Serialize an `XmlDocument` to a compact UTF-8 `ByteArray`. -/
def toUTF8 (doc : XmlDocument) : ByteArray :=
  let buf := ByteArray.emptyWithCapacity 256
  let buf :=
    match doc.prolog with
    | none => buf
    | some p => Serializer.writeProlog buf p
  Serializer.writeNodeCompact doc.root buf

/-- Serialize an `XmlNode` to a compact UTF-8 `ByteArray`. -/
def nodeToUTF8 (n : XmlNode) : ByteArray :=
  Serializer.writeNodeCompact n (ByteArray.emptyWithCapacity 128)

/-- Serialize an `XmlDocument` to a compact XML 1.0 `String`. -/
def stringify (doc : XmlDocument) : String :=
  utf8ToString (toUTF8 doc)

/-- Alias for `Xml.stringify`. -/
@[inline] def render (doc : XmlDocument) : String :=
  stringify doc

/-- Serialize an `XmlNode` to a compact XML 1.0 `String`. -/
def stringifyNode (n : XmlNode) : String :=
  utf8ToString (nodeToUTF8 n)

/-- Alias for `Xml.stringifyNode`. -/
@[inline] def renderNode (n : XmlNode) : String :=
  stringifyNode n

/-- Pretty-print an `XmlNode` with `indent` spaces per nesting level. -/
def prettyNode (n : XmlNode) (indent : Nat := 2) : String :=
  let buf := Serializer.writeNodePretty n indent 0 (ByteArray.emptyWithCapacity 256)
  utf8ToString buf

/-- Pretty-print an `XmlDocument` with `indent` spaces per nesting level. -/
def pretty (doc : XmlDocument) (indent : Nat := 2) : String :=
  let buf := ByteArray.emptyWithCapacity 256
  let buf :=
    match doc.prolog with
    | none => buf
    | some p =>
      let b := Serializer.writeProlog buf p
      Serializer.appendByte b 0x0A
  let buf := Serializer.writeNodePretty doc.root indent 0 buf
  utf8ToString buf

end Xml

end LakeportXml
